#!/bin/bash
set -Eeuo pipefail

# EC2 user data for the disposable Wiz exercise VM on Amazon Linux 2.
# Replace the password placeholder before launching the instance.
: "${MONGO_USER:?Set MONGO_USER before running this script}"
: "${MONGO_PASSWORD:?Set a new MONGO_PASSWORD before running this script}"
: "${BACKUP_BUCKET:?Set BACKUP_BUCKET before running this script}"
: "${AWS_REGION:?Set AWS_REGION before running this script}"

yum update -y
yum install -y ca-certificates curl awscli cronie tar gzip shadow-utils

# Install the outdated MongoDB 4.4 Community binaries and separate database tools.
cd /tmp
curl -fsSLO https://fastdl.mongodb.org/linux/mongodb-linux-x86_64-amazon2-4.4.32.tgz
mkdir -p /tmp/mongodb-server
tar -xzf mongodb-linux-x86_64-amazon2-4.4.32.tgz -C /tmp/mongodb-server --strip-components=1
install -m 0755 /tmp/mongodb-server/bin/* /usr/local/bin/

curl -fsSLO https://fastdl.mongodb.org/tools/db/mongodb-database-tools-amazon2-x86_64-100.20.1.tgz
mkdir -p /tmp/mongodb-tools
tar -xzf mongodb-database-tools-amazon2-x86_64-100.20.1.tgz -C /tmp/mongodb-tools --strip-components=1
install -m 0755 /tmp/mongodb-tools/bin/* /usr/local/bin/

# Create a dedicated service account and data directories.
id mongodb >/dev/null 2>&1 || useradd --system --no-create-home --shell /sbin/nologin mongodb
mkdir -p /var/lib/mongodb /var/log/mongodb
chown -R mongodb:mongodb /var/lib/mongodb /var/log/mongodb

# Start MongoDB on localhost only for initial user creation.
cat > /etc/mongod.conf <<'MONGOEOF'
storage:
  dbPath: /var/lib/mongodb
systemLog:
  destination: file
  logAppend: true
  path: /var/log/mongodb/mongod.log
net:
  port: 27017
  bindIp: 127.0.0.1
MONGOEOF

cat > /etc/systemd/system/mongod.service <<'SERVICEEOF'
[Unit]
Description=MongoDB 4.4 database server
After=network.target

[Service]
User=mongodb
Group=mongodb
ExecStart=/usr/local/bin/mongod --config /etc/mongod.conf
Restart=on-failure
LimitNOFILE=64000

[Install]
WantedBy=multi-user.target
SERVICEEOF

systemctl daemon-reload
systemctl enable --now mongod

for attempt in $(seq 1 60); do
  if mongo --quiet --eval 'db.runCommand({ping:1}).ok' | grep -q '^1$'; then
    break
  fi
  sleep 2
done

mongo admin --quiet --eval "db.createUser({user:'${MONGO_USER}',pwd:'${MONGO_PASSWORD}',roles:[{role:'readWrite',db:'wizexercise'}]})"

# Bind to loopback and this VM's private address; the security group limits
# remote MongoDB traffic to the EKS worker-node security group.
TOKEN=$(curl -fsS -X PUT -H 'X-aws-ec2-metadata-token-ttl-seconds: 21600' http://169.254.169.254/latest/api/token)
PRIVATE_IP=$(curl -fsS -H "X-aws-ec2-metadata-token: ${TOKEN}" http://169.254.169.254/latest/meta-data/local-ipv4)
cat > /etc/mongod.conf <<MONGOEOF
storage:
  dbPath: /var/lib/mongodb
systemLog:
  destination: file
  logAppend: true
  path: /var/log/mongodb/mongod.log
net:
  port: 27017
  bindIp: 127.0.0.1,${PRIVATE_IP}
security:
  authorization: enabled
MONGOEOF
systemctl restart mongod

# Keep backup credentials in a root-only file used by the daily cron job.
cat > /etc/wiz-mongodb-backup.env <<ENVEOF
MONGO_USER='${MONGO_USER}'
MONGO_PASSWORD='${MONGO_PASSWORD}'
BACKUP_BUCKET='${BACKUP_BUCKET}'
AWS_REGION='${AWS_REGION}'
ENVEOF
chmod 600 /etc/wiz-mongodb-backup.env

cat > /usr/local/bin/mongodb-daily-backup <<'BACKUPEOF'
#!/bin/bash
set -Eeuo pipefail
source /etc/wiz-mongodb-backup.env
STAMP=$(date -u +%Y-%m-%dT%H-%M-%SZ)
URI="mongodb://${MONGO_USER}:${MONGO_PASSWORD}@127.0.0.1:27017/?authSource=admin"
mongodump --uri="${URI}" --db wizexercise --archive --gzip \
  | aws s3 cp - "s3://${BACKUP_BUCKET}/mongodb/${STAMP}.archive.gz" --region "${AWS_REGION}"
BACKUPEOF
chmod 700 /usr/local/bin/mongodb-daily-backup
echo '15 2 * * * root /usr/local/bin/mongodb-daily-backup >> /var/log/mongodb-daily-backup.log 2>&1' > /etc/cron.d/mongodb-daily-backup
chmod 644 /etc/cron.d/mongodb-daily-backup
systemctl enable --now crond

echo "MongoDB 4.4 setup finished. Private address: ${PRIVATE_IP}"

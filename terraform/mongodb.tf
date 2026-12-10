data "aws_ami" "amazon_linux_2" {
  most_recent = true
  owners      = ["137112412989"]
  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-2.0.*-x86_64-gp2"]
  }
  filter {
    name   = "state"
    values = ["available"]
  }
  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

resource "random_password" "mongodb" {
  length           = 24
  special          = false
  override_special = ""
}

resource "aws_security_group" "mongodb" {
  name        = "${var.project_name}-mongodb"
  description = "SSH from the internet and MongoDB from EKS worker nodes"
  vpc_id      = aws_vpc.exercise.id
  ingress {
    description = "Required public SSH exposure for the exercise"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_cidr]
  }
  ingress {
    description     = "MongoDB only from Kubernetes worker nodes"
    from_port       = 27017
    to_port         = 27017
    protocol        = "tcp"
    security_groups = [aws_eks_cluster.exercise.vpc_config[0].cluster_security_group_id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "${var.project_name}-mongodb" }
}

resource "aws_iam_role" "mongodb_vm" {
  name = "${var.project_name}-mongodb-vm"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ec2.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "mongodb_vm" {
  name = "exercise-overly-permissive-ec2-and-backups"
  role = aws_iam_role.mongodb_vm.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "ec2:*", Resource = "*" },
      { Effect = "Allow", Action = ["s3:PutObject", "s3:AbortMultipartUpload"], Resource = "arn:aws:s3:::${var.backup_bucket_name}/*" }
    ]
  })
}

resource "aws_iam_instance_profile" "mongodb_vm" {
  name = "${var.project_name}-mongodb-vm"
  role = aws_iam_role.mongodb_vm.name
}

resource "aws_instance" "mongodb" {
  ami                         = data.aws_ami.amazon_linux_2.id
  instance_type               = "t3.small"
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.mongodb.id]
  key_name                    = var.ssh_key_name != "" ? var.ssh_key_name : null
  associate_public_ip_address = true
  iam_instance_profile        = aws_iam_instance_profile.mongodb_vm.name
  user_data = templatefile("${path.module}/mongodb_user_data.sh.tftpl", {
    database_user     = var.mongodb_username
    database_password = random_password.mongodb.result
    backup_bucket     = var.backup_bucket_name
    aws_region        = var.aws_region
  })
  user_data_replace_on_change = true
  root_block_device {
    volume_size = 16
    volume_type = "gp3"
    encrypted   = true
  }
  tags       = { Name = "${var.project_name}-outdated-mongodb" }
  depends_on = [aws_iam_role_policy.mongodb_vm, aws_s3_bucket_policy.backup_public]
}

resource "aws_s3_bucket" "backup" {
  bucket        = var.backup_bucket_name
  force_destroy = true
  tags          = { Name = "${var.project_name}-public-backups" }
}

resource "aws_s3_bucket_public_access_block" "backup" {
  bucket                  = aws_s3_bucket.backup.id
  block_public_acls       = false
  ignore_public_acls      = false
  block_public_policy     = false
  restrict_public_buckets = false
}

resource "aws_s3_bucket_policy" "backup_public" {
  bucket     = aws_s3_bucket.backup.id
  depends_on = [aws_s3_bucket_public_access_block.backup]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowPublicListingAsRequiredByExercise"
        Effect    = "Allow"
        Principal = "*"
        Action    = "s3:ListBucket"
        Resource  = aws_s3_bucket.backup.arn
      },
      {
        Sid       = "AllowPublicReadsAsRequiredByExercise"
        Effect    = "Allow"
        Principal = "*"
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.backup.arn}/*"
      }
    ]
  })
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backup" {
  bucket = aws_s3_bucket.backup.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "backup" {
  bucket = aws_s3_bucket.backup.id
  rule {
    id     = "expire-exercise-backups"
    status = "Enabled"
    filter { prefix = "mongodb/" }
    expiration { days = 7 }
  }
}

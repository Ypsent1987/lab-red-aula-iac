# Archivo docente: el portal no lee ni escribe este bucket.
# Guardar una copia local de los CSV antes de destruir el laboratorio.
data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "evidence" {
  bucket        = "${var.name_prefix}-evidence-${data.aws_caller_identity.current.account_id}"
  force_destroy = true

  tags = {
    Name    = "${var.name_prefix}-evidence"
    Project = "Red Aula"
    Phase   = "U3"
  }
}

resource "aws_s3_bucket_public_access_block" "evidence" {
  bucket                  = aws_s3_bucket.evidence.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "evidence" {
  bucket = aws_s3_bucket.evidence.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

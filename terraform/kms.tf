# kms.tf
resource "aws_kms_key" "main" {
  description             = "App CMK for S3, DynamoDB, and SNS"
  deletion_window_in_days = 7
  enable_key_rotation     = true
}

resource "aws_kms_alias" "main" {
  name          = "alias/app-cmk"
  target_key_id = aws_kms_key.main.key_id
}


# dynamodb.tf
resource "aws_dynamodb_table" "files" {
  name         = "Files"
  hash_key     = "Filename"  
  billing_mode = "PAY_PER_REQUEST"
  range_key    = "UploadTimestamp" 

  attribute {
    name = "Filename"
    type = "S"
  }

  attribute {
    name = "UploadTimestamp"
    type = "S"
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.main.arn
  }
}
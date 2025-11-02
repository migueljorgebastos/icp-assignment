# Package the Lambda function code
data "archive_file" "on_create_zip" {
  type        = "zip"
  source_dir  = "${path.module}/lambdas/on_create"
  output_path = "${path.module}/lambdas/on_create.zip"
}

data "archive_file" "ddb_writer_zip" {
  type        = "zip"
  source_dir  = "${path.module}/lambdas/ddb_writer"
  output_path = "${path.module}/lambdas/ddb_writer.zip"
}

data "archive_file" "security_audit_zip" {
  type        = "zip"
  source_dir  = "${path.module}/lambdas/security_audit"
  output_path = "${path.module}/lambdas/security_audit.zip"
}

# Lambda function
resource "aws_lambda_function" "on_create" {
  function_name = "on-create"
  role          = aws_iam_role.on_create_role.arn
  runtime       = "python3.11"
  handler       = "main.handler"
  filename      = data.archive_file.on_create_zip.output_path
  source_code_hash = data.archive_file.on_create_zip.output_base64sha256
    depends_on = [aws_dynamodb_table.files]
}

resource "aws_lambda_function" "ddb_writer" {
  function_name = "ddb-writer"
  role          = aws_iam_role.ddb_writer_role.arn
  runtime       = "python3.11"
  handler       = "main.handler"
  filename      = data.archive_file.ddb_writer_zip.output_path
  source_code_hash = data.archive_file.ddb_writer_zip.output_base64sha256

  environment {
    variables = {
      FILES_TABLE = aws_dynamodb_table.files.name
    }
  }
  
}

resource "aws_lambda_function" "security_audit" {
  function_name = "security-audit"
  role          = aws_iam_role.security_audit_role.arn
  runtime       = "python3.11"
  handler       = "main.handler"
  filename      = data.archive_file.security_audit_zip.output_path
  source_code_hash = data.archive_file.security_audit_zip.output_base64sha256

  environment {
    variables = {
      ALERT_TOPIC_ARN = aws_sns_topic.security_alerts.arn
    }
  }
}

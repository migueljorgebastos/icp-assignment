# IAM role for Lambda execution
data "aws_iam_policy_document" "assume_lambda" {
  statement {
    effect = "Allow"
    actions = ["sts:AssumeRole"]
    principals { 
      type = "Service"
      identifiers = ["lambda.amazonaws.com"] 
    }
  }
}

resource "aws_iam_role" "lambda_basic_role" {
  name               = "lambda-basic-exec"
  assume_role_policy = data.aws_iam_policy_document.assume_lambda.json
}


resource "aws_iam_policy" "lambda_basic_logs" {
  name   = "lambda-basic-logs"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Effect = "Allow",
      Action = ["logs:CreateLogGroup","logs:CreateLogStream","logs:PutLogEvents"],
      Resource = "*"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_basic_logs_attach" {
  role       = aws_iam_role.lambda_basic_role.name
  policy_arn = aws_iam_policy.lambda_basic_logs.arn
}

# IAM role for on-create lambda to start Step Functions 
resource "aws_iam_role" "on_create_role" {
  name               = "on-create-role"
  assume_role_policy = data.aws_iam_policy_document.assume_lambda.json
}

resource "aws_iam_policy" "on_create_policy" {
  name   = "on-create-policy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect   = "Allow",
        Action   = ["states:StartExecution"],
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "on_create_logs" {
  role       = aws_iam_role.on_create_role.name
  policy_arn = aws_iam_policy.lambda_basic_logs.arn
}
resource "aws_iam_role_policy_attachment" "on_create_start" {
  role       = aws_iam_role.on_create_role.name
  policy_arn = aws_iam_policy.on_create_policy.arn
}

# Role for ddb-writer lambda (least-priv)
resource "aws_iam_role" "ddb_writer_role" {
  name               = "ddb-writer-role"
  assume_role_policy = data.aws_iam_policy_document.assume_lambda.json
}

resource "aws_iam_policy" "ddb_writer_policy" {
  name   = "ddb-writer-policy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect   = "Allow",
        Action   = ["dynamodb:PutItem"],
        Resource = aws_dynamodb_table.files.arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ddb_writer_logs" {
  role       = aws_iam_role.ddb_writer_role.name
  policy_arn = aws_iam_policy.lambda_basic_logs.arn
}
resource "aws_iam_role_policy_attachment" "ddb_writer_attach" {
  role       = aws_iam_role.ddb_writer_role.name
  policy_arn = aws_iam_policy.ddb_writer_policy.arn
}

# Role for Step Functions to invoke the writer lambda & log
data "aws_iam_policy_document" "assume_sfn" {
  statement {
    actions = ["sts:AssumeRole"]
    principals { 
      type = "Service" 
      identifiers = ["states.amazonaws.com"] 
      }
  }
}

resource "aws_iam_role" "sfn_role" {
  name               = "sfn-exec-role"
  assume_role_policy = data.aws_iam_policy_document.assume_sfn.json
}

resource "aws_iam_policy" "sfn_policy" {
  name   = "sfn-invoke-writer"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect   = "Allow",
        Action   = ["lambda:InvokeFunction"],
        Resource = "*"
      },
      {
        Effect = "Allow",
        Action = [
          "logs:CreateLogDelivery","logs:GetLogDelivery",
          "logs:UpdateLogDelivery","logs:DeleteLogDelivery",
          "logs:ListLogDeliveries","logs:CreateLogGroup","logs:CreateLogStream",
          "logs:PutLogEvents","logs:DescribeLogGroups","logs:DescribeLogStreams"
        ],
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "sfn_attach" {
  role       = aws_iam_role.sfn_role.name
  policy_arn = aws_iam_policy.sfn_policy.arn
}

# Role for security-audit lambda 
resource "aws_iam_role" "security_audit_role" {
  name               = "security-audit-role"
  assume_role_policy = data.aws_iam_policy_document.assume_lambda.json
}

resource "aws_iam_policy" "security_audit_policy" {
  name   = "security-audit-policy"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      { Effect="Allow", Action=["s3:ListAllMyBuckets"], Resource="*" },
      { Effect="Allow", Action=["s3:GetBucketEncryption"], Resource="arn:aws:s3:::*" },
      { Effect="Allow", Action=["dynamodb:ListTables"], Resource="*" },
      { Effect="Allow", Action=["dynamodb:DescribeTable"], Resource=aws_dynamodb_table.files.arn },
      { Effect="Allow", Action=["sns:Publish"], Resource=aws_sns_topic.security_alerts.arn }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "security_audit_logs" {
  role       = aws_iam_role.security_audit_role.name
  policy_arn = aws_iam_policy.lambda_basic_logs.arn
}
resource "aws_iam_role_policy_attachment" "security_audit_attach" {
  role       = aws_iam_role.security_audit_role.name
  policy_arn = aws_iam_policy.security_audit_policy.arn
}


data "aws_iam_policy_document" "uploads_bucket_policy" {
  # Deny HTTP (require HTTPS)
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    resources = [
      aws_s3_bucket.uploads.arn,
      "${aws_s3_bucket.uploads.arn}/*"
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }

  # Deny PUT without SSE header
  statement {
    sid     = "DenyUnEncryptedObjectUploads"
    effect  = "Deny"
    actions = ["s3:PutObject"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    resources = ["${aws_s3_bucket.uploads.arn}/*"]

    condition {
      test     = "Null"
      variable = "s3:x-amz-server-side-encryption"
      values   = ["true"]
    }
  }
}

resource "aws_s3_bucket_policy" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  policy = data.aws_iam_policy_document.uploads_bucket_policy.json
}


## SMS publish
resource "aws_iam_policy" "kms_for_sns_publish" {
  name   = "kms-for-sns-publish"
  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Effect   = "Allow",
      Action   = ["kms:Encrypt","kms:GenerateDataKey*"],
      Resource = aws_kms_key.main.arn
    }]
  })
}

resource "aws_iam_role_policy_attachment" "security_audit_kms_publish" {
  role       = aws_iam_role.security_audit_role.name
  policy_arn = aws_iam_policy.kms_for_sns_publish.arn
}
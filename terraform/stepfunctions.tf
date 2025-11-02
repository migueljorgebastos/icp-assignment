locals {
  sfn_definition = jsonencode({
    Comment = "Track uploaded file in DynamoDB with error handling",
    Version = "1.0",
    StartAt = "WriteToDynamoDB",
    States = {
      WriteToDynamoDB = {
        Type      = "Task",
        Resource  = "arn:aws:states:::lambda:invoke",
        Parameters = {
          # Use your lambda ref here (you had aws_lambda_function.ddb_writer.arn)
          FunctionName = aws_lambda_function.ddb_writer.arn,
          # Pass the entire input through to the Lambda as Payload
          Payload = { "Input.$" = "$" }
        },
        Retry = [
          {
            ErrorEquals     = ["Lambda.ServiceException","Lambda.AWSLambdaException","Lambda.SdkClientException"],
            IntervalSeconds = 2,
            MaxAttempts     = 3,
            BackoffRate     = 2.0
          }
        ],
        Catch = [
          { ErrorEquals = ["States.ALL"], Next = "NotifyFailure" }
        ],
        End = true
      },
      NotifyFailure = {
        Type  = "Fail",
        Cause = "DynamoDB write failed"
      }
    }
  })
}

# count set to zero to run with localstack
resource "aws_sfn_state_machine" "tracker" {
  count      = 0
  name       = "file-tracker"
  role_arn   = aws_iam_role.sfn_role.arn
  definition = local.sfn_definition
  type       = "STANDARD"
}

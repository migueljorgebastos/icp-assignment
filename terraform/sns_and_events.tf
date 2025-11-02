resource "aws_sns_topic" "security_alerts" {
  name = "security-alerts"
  kms_master_key_id = aws_kms_key.main.arn
}

resource "aws_sns_topic_subscription" "security_team" {
  topic_arn = aws_sns_topic.security_alerts.arn
  protocol  = "email"
  endpoint  = "migueljbastos@gmail.com"
}

# Schedule the audit lambda every 5 minutes
resource "aws_cloudwatch_event_rule" "audit_schedule" {
  name                = "security-audit-schedule"
  schedule_expression = "rate(5 minutes)"
}

# Provides an EventBridge Target resource.
resource "aws_cloudwatch_event_target" "audit_target" {
  rule      = aws_cloudwatch_event_rule.audit_schedule.name
  target_id = "security-audit"
  arn       = aws_lambda_function.security_audit.arn
}

# AWS Lambda function or SNS topic invoked by an EventBridge rule
resource "aws_lambda_permission" "allow_events_to_invoke_audit" {
  statement_id  = "AllowEventsInvokeAudit"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.security_audit.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.audit_schedule.arn
}

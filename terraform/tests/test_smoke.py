import os
import sys
import types

class _FakeDynamoDB:
    def put_item(self, **kwargs):
        # No-op: pretend the write succeeded
        return {"ResponseMetadata": {"HTTPStatusCode": 200}}
    # control-plane (used by security_audit)
    def list_tables(self):
        return {"TableNames": ["Files"]}

    def describe_table(self, TableName):
        # Pretend SSE is enabled so audit finds nothing to alert
        return {"Table": {"SSEDescription": {"Status": "ENABLED"}}}

class _FakeStepFunctions:
    def start_execution(self, **kwargs):
        # No-op: pretend it started a state machine execution
        return {"executionArn": "arn:aws:states:eu-central-1:000000000000:execution:sm:exec"}

class _FakeS3:
    # Some code uses list_buckets, others list_all_my_buckets; stub both
    def list_buckets(self):
        return {"Buckets": [{"Name": "uploads-bucket"}]}
    def list_all_my_buckets(self):
        return {"Buckets": [{"Name": "uploads-bucket"}]}
    # Some code uses GetBucketEncryption or GetEncryptionConfiguration; stub both
    def get_bucket_encryption(self, **kwargs):
        # Pretend the bucket is encrypted (no alert)
        return {"ServerSideEncryptionConfiguration": {"Rules": [{"ApplyServerSideEncryptionByDefault": {"SSEAlgorithm": "aws:kms"}}]}}
    def get_encryption_configuration(self, **kwargs):
        # Alias for the same intent
        return self.get_bucket_encryption(**kwargs)

class _FakeDynamoDBControl:
    def list_tables(self):
        return {"TableNames": ["Files"]}
    def describe_table(self, TableName):
        # Pretend DDB SSE is enabled
        return {"Table": {"SSEDescription": {"Status": "ENABLED"}}}

class _FakeSNS:
    def publish(self, **kwargs):
        # Capture publishes if needed; we just return success
        return {"MessageId": "msg-123"}

def _fake_boto3_client(service_name, *a, **k):
    if service_name == "dynamodb":
        # Writer Lambda typically uses the data-plane client; audit may use control-plane too.
        return _FakeDynamoDB()
    if service_name == "stepfunctions":
        return _FakeStepFunctions()
    if service_name == "s3":
        return _FakeS3()
    if service_name == "sns":
        return _FakeSNS()
    # Some audit code may use a separate ddb client for control plane ops
    if service_name == "dynamodbcontrol" or service_name == "dynamodb_control":
        return _FakeDynamoDBControl()
    # Fallback: return a blank object so unexpected calls don't explode
    return types.SimpleNamespace()


def _prepare_env_and_import(package_path, module_import):
    """
    - Adds the repository root (the dir that contains 'lambdas/') to sys.path
    - Stubs boto3 BEFORE importing the module
    - Sets minimal AWS env vars so code that reads them is happy
    - Imports and returns the requested module object
    """
    # Ensure the directory that contains 'lambdas/' is on sys.path
    root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    if root not in sys.path:
        sys.path.insert(0, root)

    # Stub boto3 BEFORE import so module-level clients use the fake
    fake_boto3 = types.SimpleNamespace(client=_fake_boto3_client)
    sys.modules.setdefault("boto3", fake_boto3)

    os.environ.setdefault(
        "ALERT_TOPIC_ARN",
        "arn:aws:sns:eu-central-1:000000000000:security-alerts"
    )

    # Minimal env
    os.environ.setdefault("AWS_DEFAULT_REGION", "eu-central-1")
    os.environ.setdefault("AWS_ACCESS_KEY_ID", "test")
    os.environ.setdefault("AWS_SECRET_ACCESS_KEY", "test")
    # Make sure no LocalStack endpoints leak in
    for k in ["AWS_ENDPOINT_URL", "AWS_PROFILE", "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY"]:
        os.environ.pop(k, None)

    # Now import the target module
    module = __import__(module_import, fromlist=["*"])
    return module

def test_ddb_writer_raises_on_missing_fields():
    """Your current ddb_writer expects UploadTimestamp in the event; empty should raise KeyError."""
    mod = _prepare_env_and_import("lambdas", "lambdas.ddb_writer.main")
    try:
        mod.handler({}, types.SimpleNamespace())
    except KeyError:
        assert True
    else:
        assert False, "Expected KeyError for missing fields"


def test_on_create_smoke_no_crash():
    """
    on_create should call Step Functions start_execution (we stubbed it).
    We just verify the handler runs without crashing with a minimal payload.
    """
    mod = _prepare_env_and_import("lambdas", "lambdas.on_create.main")
    # Minimal mock event; if your code expects specific keys, add them here
    event = {"Filename": "foo.txt", "UploadTimestamp": "2025-10-31T08:00:00Z"}
    # Should not raise
    mod.handler(event, types.SimpleNamespace())


def test_security_audit_smoke_no_crash():
    """
    security_audit should list buckets/tables and maybe publish to SNS (we stubbed all).
    We just verify it runs without crashing with an empty event.
    """
    mod = _prepare_env_and_import("lambdas", "lambdas.security_audit.main")
    # Should not raise
    mod.handler({}, types.SimpleNamespace())

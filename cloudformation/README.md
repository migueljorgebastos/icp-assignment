# CloudFormation Security Enhancements Assignment

## Goals

The original CloudFormation template failed several **cfn-nag** checks related to S3 security:

| Warning | Description |
|----------|-------------|
| **W41** | S3 bucket should have encryption at rest enabled |
| **W35** | S3 bucket should have access logging configured |
| **W51** | S3 bucket should have a bucket policy |

The goal was to **extend** (not replace) the existing stack so all findings are resolved.

---

## Thought Process

### 1. Identify Issues
Running `docker logs cfn-nag` showed three warnings:
- Missing **server-side encryption (SSE)**
- Missing **access logging** configuration
- Missing **bucket policy** enforcing security controls

### 2. Design Secure Solution
To address them properly, the template was enhanced with:
1. **Default encryption (SSE-S3)** on all buckets
2. **Access logging** enabled to a **dedicated log bucket**
3. **Bucket policies**:
    - Deny all **non-HTTPS** (unencrypted) requests
    - Deny uploads **without server-side encryption**
4. **Least privilege principle** for log delivery (only `logging.s3.amazonaws.com` allowed)
5. **Public access blocked** at both the bucket and ACL levels
6. **Ownership controls** to ensure uploaded objects are owned by the bucket owner

This design ensures:
- All data is encrypted at rest (`AES256`)
- All traffic uses HTTPS/TLS
- All actions are logged securely
- Public exposure is prevented by default

---

## Implementation Details

### Main Resources
| Resource | Type | Purpose |
|-----------|------|----------|
| **S3Bucket** | `AWS::S3::Bucket` | Main bucket with encryption, access logging, and public access blocked |
| **S3BucketPolicy** | `AWS::S3::BucketPolicy` | Enforces TLS-only access and encrypted object uploads |
| **S3LogBucket** | `AWS::S3::Bucket` | Dedicated bucket for access logs |
| **S3LogBucketPolicy** | `AWS::S3::BucketPolicy` | Allows only AWS logging service to deliver logs |
| **Outputs** | `BucketARN` | Outputs the ARN of the created S3 bucket |

---

## Local Setup and Testing

### 1. Start LocalStack

```bash
docker compose up -d
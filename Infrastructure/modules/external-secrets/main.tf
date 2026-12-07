terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.25"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.12"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
}

# --- Namespace ---

resource "kubernetes_namespace_v1" "external_secrets" {
  metadata {
    name = var.namespace
  }
}

# --- Helm: External Secrets Operator ---

resource "helm_release" "external_secrets" {
  name       = "external-secrets"
  namespace  = kubernetes_namespace_v1.external_secrets.metadata[0].name
  repository = "https://charts.external-secrets.io"
  chart      = "external-secrets"
  version    = var.chart_version
  timeout    = 600

  create_namespace = false

  values = [
    yamlencode({
      installCRDs = true

      serviceAccount = {
        create = true
        name   = var.service_account_name
        annotations = {
          "eks.amazonaws.com/role-arn" = aws_iam_role.external_secrets_irsa.arn
        }
      }

      securityContext = {
        runAsNonRoot = true
        seccompProfile = {
          type = "RuntimeDefault"
        }
      }

      resources = {
        requests = {
          cpu    = "50m"
          memory = "128Mi"
        }
        limits = {
          memory = "256Mi"
        }
      }
    })
  ]

  depends_on = [
    aws_iam_role_policy_attachment.external_secrets_policy
  ]
}

# --- IRSA: IAM Role for External Secrets Operator ---

data "aws_iam_policy_document" "external_secrets_assume_role" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.oidc_provider_url}:sub"
      values   = ["system:serviceaccount:${var.namespace}:${var.service_account_name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.oidc_provider_url}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "external_secrets_irsa" {
  name               = "${var.cluster_name}-external-secrets-irsa"
  assume_role_policy = data.aws_iam_policy_document.external_secrets_assume_role.json
}

# Scoped policy: read-only access to the specific secret prefix
data "aws_iam_policy_document" "external_secrets_policy" {
  statement {
    sid    = "AllowGetSecretValue"
    effect = "Allow"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetResourcePolicy",
      "secretsmanager:ListSecretVersionIds",
    ]
    resources = [
      aws_secretsmanager_secret.boutique.arn,
    ]
  }

  statement {
    sid       = "AllowDecryptKMS"
    effect    = "Allow"
    actions   = ["kms:Decrypt"]
    resources = [aws_kms_key.secrets.arn]
  }
}

resource "aws_iam_policy" "external_secrets" {
  name   = "${var.cluster_name}-external-secrets"
  policy = data.aws_iam_policy_document.external_secrets_policy.json
}

resource "aws_iam_role_policy_attachment" "external_secrets_policy" {
  role       = aws_iam_role.external_secrets_irsa.name
  policy_arn = aws_iam_policy.external_secrets.arn
}

# --- KMS Key for Secrets Manager encryption ---

data "aws_caller_identity" "current" {}

resource "aws_kms_key" "secrets" {
  description             = "KMS key for Secrets Manager secrets (${var.cluster_name})"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  policy = data.aws_iam_policy_document.secrets_kms_key_policy.json
}

data "aws_iam_policy_document" "secrets_kms_key_policy" {
  statement {
    sid    = "EnableRootAccountAccess"
    effect = "Allow"
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
    actions = [
      "kms:Create*",
      "kms:Describe*",
      "kms:Enable*",
      "kms:List*",
      "kms:Put*",
      "kms:Update*",
      "kms:Revoke*",
      "kms:Disable*",
      "kms:Get*",
      "kms:Delete*",
      "kms:TagResource",
      "kms:UntagResource",
      "kms:ScheduleKeyDeletion",
      "kms:CancelKeyDeletion",
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
    ]
    resources = ["*"]
  }
}

resource "aws_kms_alias" "secrets" {
  name          = "alias/${var.cluster_name}-secrets-manager"
  target_key_id = aws_kms_key.secrets.key_id
}

# --- AWS Secrets Manager: Boutique application secrets ---

resource "aws_secretsmanager_secret" "boutique" {
  name       = "${var.cluster_name}/boutique/secrets"
  kms_key_id = aws_kms_key.secrets.arn

  recovery_window_in_days = 7
}

# --- Secret Rotation ---

resource "aws_secretsmanager_secret_rotation" "boutique" {
  secret_id           = aws_secretsmanager_secret.boutique.id
  rotation_lambda_arn = aws_lambda_function.secret_rotation.arn

  rotation_rules {
    automatically_after_days = var.rotation_interval_days
  }
}

resource "aws_iam_role" "rotation_lambda" {
  name = "${var.cluster_name}-secret-rotation-lambda"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })
}

data "aws_iam_policy_document" "rotation_lambda" {
  statement {
    sid    = "SecretsManagerAccess"
    effect = "Allow"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret",
      "secretsmanager:PutSecretValue",
      "secretsmanager:UpdateSecretVersionStage",
    ]
    resources = [aws_secretsmanager_secret.boutique.arn]
  }

  statement {
    sid       = "KMSDecrypt"
    effect    = "Allow"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
    resources = [aws_kms_key.secrets.arn]
  }
}

resource "aws_iam_role_policy" "rotation_lambda" {
  name   = "secret-rotation"
  role   = aws_iam_role.rotation_lambda.id
  policy = data.aws_iam_policy_document.rotation_lambda.json
}

resource "aws_iam_role_policy_attachment" "rotation_lambda_basic" {
  role       = aws_iam_role.rotation_lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

data "archive_file" "rotation_lambda" {
  type        = "zip"
  output_path = "${path.module}/lambda/rotation.zip"

  source {
    content  = <<-PYTHON
      import boto3
      import json
      import os
      import secrets
      import string

      sm = boto3.client("secretsmanager")

      def lambda_handler(event, context):
          secret_arn = event["SecretARN"]
          token      = event["ClientRequestToken"]
          step       = event["Step"]

          if step == "createSecret":
              current = sm.get_secret_value(SecretId=secret_arn, VersionStage="AWSCURRENT")
              current_dict = json.loads(current["SecretString"])
              alphabet = string.ascii_letters + string.digits + string.punctuation
              for key in current_dict:
                  current_dict[key] = "".join(secrets.choice(alphabet) for _ in range(40))
              sm.put_secret_value(
                  SecretId=secret_arn,
                  ClientRequestToken=token,
                  SecretString=json.dumps(current_dict),
                  VersionStages=["AWSPENDING"],
              )
          elif step == "setSecret":
              pass  # No external system to update — apps read from Secrets Manager via ESO
          elif step == "testSecret":
              sm.get_secret_value(SecretId=secret_arn, VersionId=token, VersionStage="AWSPENDING")
          elif step == "finishSecret":
              metadata = sm.describe_secret(SecretId=secret_arn)
              current_version = None
              for version_id, stages in metadata["VersionIdsToStages"].items():
                  if "AWSCURRENT" in stages:
                      current_version = version_id
                      break
              sm.update_secret_version_stage(
                  SecretId=secret_arn,
                  VersionStage="AWSCURRENT",
                  MoveToVersionId=token,
                  RemoveFromVersionId=current_version,
              )
              sm.update_secret_version_stage(
                  SecretId=secret_arn,
                  VersionStage="AWSPENDING",
                  RemoveFromVersionId=token,
              )
    PYTHON
    filename = "index.py"
  }
}

resource "aws_lambda_function" "secret_rotation" {
  function_name    = "${var.cluster_name}-secret-rotation"
  role             = aws_iam_role.rotation_lambda.arn
  handler          = "index.lambda_handler"
  runtime          = "python3.12"
  timeout          = 60
  filename         = data.archive_file.rotation_lambda.output_path
  source_code_hash = data.archive_file.rotation_lambda.output_base64sha256
}

resource "aws_lambda_permission" "secrets_manager" {
  statement_id  = "AllowSecretsManagerInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.secret_rotation.function_name
  principal     = "secretsmanager.amazonaws.com"
  source_arn    = aws_secretsmanager_secret.boutique.arn
}

# Seed the secret with placeholder values — real values should be set
# out-of-band via AWS CLI or console before deploying workloads.
resource "aws_secretsmanager_secret_version" "boutique" {
  secret_id = aws_secretsmanager_secret.boutique.id

  secret_string = jsonencode({
    postgres-password  = var.initial_postgres_password
    jwt-secret         = var.initial_jwt_secret
    jwt-refresh-secret = var.initial_jwt_refresh_secret
  })

  lifecycle {
    ignore_changes = [secret_string]
  }
}

# --- ClusterSecretStore: Shared store for all namespaces ---

resource "kubernetes_manifest" "cluster_secret_store" {
  manifest = {
    apiVersion = "external-secrets.io/v1beta1"
    kind       = "ClusterSecretStore"
    metadata = {
      name = "aws-secrets-manager"
    }
    spec = {
      provider = {
        aws = {
          service = "SecretsManager"
          region  = var.region
          auth = {
            jwt = {
              serviceAccountRef = {
                name      = var.service_account_name
                namespace = var.namespace
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.external_secrets]
}

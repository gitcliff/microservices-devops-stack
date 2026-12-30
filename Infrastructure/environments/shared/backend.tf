terraform {
  backend "s3" {
    bucket       = "eks-cluster-tfstate-store"
    key          = "shared/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true
    encrypt      = true
  }
}

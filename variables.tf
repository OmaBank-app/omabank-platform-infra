variable "subscription_id" {
  type        = string
  description = "Azure Subscription ID injected by pipeline"
  sensitive   = true
}

variable "tenant_id" {
  type        = string
  description = "Azure Tenant ID used for OIDC authentication"
  sensitive   = true
}

variable "client_id" {
  type        = string
  description = "Service Principal App ID used for OIDC authentication"
  sensitive   = true
}

variable "environment" {
  type        = string
  description = "Target deployment environment to segment resources"

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "The environment variable must be strictly 'dev' or 'prod'."
  }
}

variable "location" {
  type        = string
  description = "Primary Azure region for resource groups and deployments"
  default     = "southafricanorth"

  validation {
    # Guardrail ensuring team members only deploy to regions allowed by my Azure student account policy
    condition     = contains(["southafricanorth"], var.location)
    error_message = "Selected region is unauthorized or incompatible with subscription policies."
  }
}

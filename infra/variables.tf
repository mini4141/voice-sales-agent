variable "region" {
  type    = string
  default = "ap-southeast-2"
}

variable "project" {
  type    = string
  default = "voice-sales-agent"
}

variable "image_tag" {
  description = "Tag of the images pushed to ECR by scripts/deploy.sh"
  type        = string
  default     = "cloud"
}

variable "llm_provider" {
  description = "bedrock, or mock when Bedrock model access is not enabled"
  type        = string
  default     = "bedrock"
}

variable "bedrock_model_id" {
  description = "Claude model or inference profile id for the Converse API"
  type        = string
  default     = "au.anthropic.claude-haiku-5-5"
}

variable "embed_provider" {
  description = "bedrock (Titan Text Embeddings v2) or hash"
  type        = string
  default     = "bedrock"
}

variable "tts_provider" {
  type    = string
  default = "polly"
}

variable "enable_cdn" {
  description = "Create the CloudFront distribution for widget.js (false when the account is not allowed to)"
  type        = bool
  default     = true
}

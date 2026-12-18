output "url" {
  description = "Public status page."
  value       = module.api.uri
}

output "image" {
  description = "Image currently deployed. Pull request plans reuse it."
  value       = var.image
}

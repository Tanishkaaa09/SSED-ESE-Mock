terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 3.0"
    }
  }
}

provider "docker" {
  host = "npipe:////.//pipe//docker_engine"
}

resource "docker_network" "lab3_network" {
  name = "terraform-lab3-network"

  labels {
    label = "environment"
    value = "practical-exam"
  }
}

resource "docker_image" "nginx" {
  name         = "nginx:1.27-alpine"
  keep_locally = true
}

resource "docker_container" "lab3_app" {
  name  = "terraform-lab3-nginx"
  image = docker_image.nginx.image_id

  ports {
    internal = 80
    external = 8088
  }

  networks_advanced {
    name = docker_network.lab3_network.name
  }

  labels {
    label = "project"
    value = "SSED-ESE-Mock-v2"
  }

  labels {
    label = "managed-by"
    value = "terraform"
  }

  labels {
    label = "lab"
    value = "lab3-iac"
  }
}

output "app_url" {
  description = "URL of the Terraform-managed Nginx container"
  value       = "http://localhost:8088"
}
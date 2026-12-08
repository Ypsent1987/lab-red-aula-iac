# Instancia el modulo de red utilizando los valores
# definidos por el caso demostrativo del laboratorio.

module "network" {
  source = "./modules/network"

  name_prefix          = var.name_prefix
  vpc_cidr             = var.vpc_cidr
  public_subnet_cidr   = var.public_subnet_cidr
  availability_zone    = var.availability_zone
  public_subnet_b_cidr = var.public_subnet_b_cidr
  availability_zone_b  = var.availability_zone_b
  allowed_http_cidr    = var.allowed_http_cidr
  observer_http_cidr   = var.observer_http_cidr

}

# Conecta el balanceador con la VPC, las dos subredes
# y el grupo de seguridad creados por el modulo de red.
module "load_balancer" {
  source = "./modules/load_balancer"

  name_prefix = var.name_prefix
  vpc_id      = module.network.vpc_id
  public_subnet_ids = [
    module.network.public_subnet_id,
    module.network.public_subnet_b_id
  ]
  alb_security_group_id = module.network.alb_security_group_id
}

# Despliega dos instancias del portal U3 en las subredes publicas.
# El grupo las registra como destinos del balanceador.
module "compute_group" {
  source = "./modules/compute_group"

  name_prefix = var.name_prefix
  subnet_ids = [
    module.network.public_subnet_id,
    module.network.public_subnet_b_id
  ]
  security_group_id = module.network.web_security_group_id
  target_group_arn  = module.load_balancer.target_group_arn
  instance_type     = var.instance_type

  # Inserta la versión y la compilación en el script de arranque.
  user_data = templatefile(
    "${path.module}/user_data/user_data_red_aula_u3_aws.sh.tftpl",
    {
      portal_version       = var.portal_version
      build_ref            = var.build_ref
      portal_html_gzip_b64 = base64gzip(file("${path.module}/portal/index.html"))
      portal_app_gzip_b64  = base64gzip(file("${path.module}/user_data/app.py"))
      aws_region           = var.aws_region
      asg_name             = "${var.name_prefix}-asg"
      target_group_arn     = module.load_balancer.target_group_arn
    }
  )
}

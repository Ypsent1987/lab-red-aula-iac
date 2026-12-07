#!/usr/bin/env bash
# Pipeline local de infraestructura para AWS CloudShell.
# Uso: bash scripts/pipeline-u3.sh check|plan|apply|verify|destroy
set -euo pipefail
export AWS_PAGER=""

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT"
REGION=us-east-1
ASG=lab-red-aula-u3-asg
PLAN="$ROOT/u3-pipeline.tfplan"
STAGE=${1:-}

fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || fail "Falta $1 en esta sesion."; }

preflight() {
  need aws
  need terraform
  need curl
  aws sts get-caller-identity --query Account --output text >/dev/null
  [[ -n ${TF_VAR_allowed_http_cidr:-} ]] || fail 'Defina TF_VAR_allowed_http_cidr con su IP publica /32.'
  [[ $TF_VAR_allowed_http_cidr != '0.0.0.0/0' ]] || fail 'No se permite abrir el boton a todo Internet.'
  [[ -n ${TF_VAR_observer_http_cidr:-} ]] || fail 'Defina TF_VAR_observer_http_cidr con la IP de CloudShell /32.'

  local az offered
  for az in us-east-1a us-east-1b; do
    offered=$(aws ec2 describe-instance-type-offerings --region "$REGION" \
      --location-type availability-zone \
      --filters "Name=instance-type,Values=m7i-flex.large" "Name=location,Values=$az" \
      --query 'length(InstanceTypeOfferings)' --output text)
    [[ $offered == 1 ]] || fail "m7i-flex.large no aparece en $az."
  done

  local r count
  for r in us-east-1 us-west-2; do
    count=$(aws ec2 describe-instances --region "$r" \
      --filters Name=instance-state-name,Values=pending,running,stopping,stopped \
      --query 'length(Reservations[].Instances[])' --output text)
    printf 'EC2 no terminadas en %s: %s\n' "$r" "$count"
  done
  echo 'Revise presupuesto Learner Lab, margen de vCPU y tiempo de sesion; la cuota API esta denegada.'
}

check() {
  need terraform
  terraform fmt -check -recursive
  terraform init -backend=false -input=false
  terraform validate
  echo 'Controles Terraform correctos.'
}

plan() {
  preflight
  terraform init -input=false
  terraform fmt -check -recursive
  terraform validate
  terraform plan -input=false -out="$PLAN"
  terraform show -no-color "$PLAN"
  printf 'Plan guardado: %s\n' "$PLAN"
}

apply_plan() {
  preflight
  [[ -f $PLAN ]] || fail 'Primero ejecute la etapa plan.'
  terraform show -no-color "$PLAN"
  local answer
  read -r -p 'Revise el plan. Escriba APLICAR para continuar: ' answer
  [[ $answer == APLICAR ]] || fail 'Aplicacion cancelada.'
  terraform apply -input=false "$PLAN"
  echo 'Apply terminado. Ejecute verify y conserve la salida.'
}

verify() {
  preflight
  local desired healthy_ids healthy_targets tg url code drift attempt
  desired=$(aws autoscaling describe-auto-scaling-groups --region "$REGION" \
    --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[0].DesiredCapacity' --output text)
  [[ $desired == 2 ]] || fail "Capacidad deseada inesperada: $desired."

  tg=$(terraform output -raw target_group_arn)
  url=$(terraform output -raw portal_url)
  for attempt in {1..30}; do
    healthy_ids=$(aws autoscaling describe-auto-scaling-groups --region "$REGION" \
      --auto-scaling-group-names "$ASG" \
      --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService` && HealthStatus==`Healthy`].InstanceId' --output text)
    healthy_targets=$(aws elbv2 describe-target-health --region "$REGION" \
      --target-group-arn "$tg" \
      --query 'TargetHealthDescriptions[?TargetHealth.State==`healthy`].Target.Id' --output text)
    code=$(curl --silent --show-error --max-time 10 --output /dev/null --write-out '%{http_code}' "$url/api/check" || true)
    if [[ $(wc -w <<<"$healthy_ids") -ge 2 && $(wc -w <<<"$healthy_targets") -ge 2 && $code == 200 ]]; then
      break
    fi
    printf 'Esperando salud (%s/30): miembros=%s destinos=%s HTTP=%s\n' \
      "$attempt" "$(wc -w <<<"$healthy_ids")" "$(wc -w <<<"$healthy_targets")" "$code"
    [[ $attempt -lt 30 ]] && sleep 30
  done
  [[ $(wc -w <<<"$healthy_ids") -ge 2 ]] || fail 'Hay menos de dos miembros sanos en ASG.'
  [[ $(wc -w <<<"$healthy_targets") -ge 2 ]] || fail 'Hay menos de dos destinos sanos.'
  [[ $code == 200 ]] || fail "El portal devolvio HTTP $code en /api/check."

  set +e
  terraform plan -input=false -detailed-exitcode -no-color
  drift=$?
  set -e
  [[ $drift == 0 ]] || fail "Plan posterior no limpio (codigo $drift); interprete antes de continuar."
  printf 'Verificacion correcta: ASG=%s, destinos sanos=%s, HTTP=200, plan sin cambios.\n' \
    "$desired" "$(wc -w <<<"$healthy_targets")"
}

destroy_lab() {
  need terraform
  need aws
  local answer
  read -r -p 'Se borrara Red Aula U3 y el bucket de evidencia. Escriba DESTRUIR-U3: ' answer
  [[ $answer == DESTRUIR-U3 ]] || fail 'Destruccion cancelada.'
  terraform destroy -input=false -auto-approve
  echo 'Recursos restantes en el estado Terraform:'
  terraform state list
  echo 'ASG con el nombre del laboratorio:'
  aws autoscaling describe-auto-scaling-groups --region "$REGION" \
    --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[].AutoScalingGroupName' --output text
  echo 'Compruebe tambien EC2, ALB y bucket desde AWS antes de cerrar.'
}

case "$STAGE" in
  check) check ;;
  plan) plan ;;
  apply) apply_plan ;;
  verify) verify ;;
  destroy) destroy_lab ;;
  *) fail 'Uso: bash scripts/pipeline-u3.sh check|plan|apply|verify|destroy' ;;
esac

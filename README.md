# Red Aula U3 — ejemplo docente en AWS

Este proyecto muestra una falla de salud **local** y la recuperación del portal Red Aula mediante un Application Load Balancer (ALB) y un Auto Scaling Group (ASG). Parte de la rama `feature/u2-aws`; la rama de trabajo es `feature/u3-red-aula`. El caso evaluado de los estudiantes es distinto. Este ejemplo no implementa su prueba de carga, su política de escalamiento por CPU ni su aplicación.

![LLD del ejemplo docente Red Aula U3](docs/red-aula-u3-lld.png)

El [LLD en formato SVG](docs/red-aula-u3-lld.svg) muestra en color el ejemplo docente y en gris cuatro ampliaciones que corresponden al caso evaluado. El diagrama describe el diseño del código de esta rama; el despliegue real se acredita por separado.

## Qué se muestra

- Terraform crea una VPC, dos subredes públicas en `us-east-1a` y `us-east-1b`, grupos de seguridad, ALB HTTP 80, Target Group con salud en `/health`, plantilla EC2 Amazon Linux 2023 y ASG con mínimo/deseado 2 y máximo 4.
- El tipo elegido es `m7i-flex.large` (2 vCPU, 8 GiB). En la sesión de preparación se comprobó su oferta en ambas zonas y `RunInstances --dry-run` devolvió `DryRunOperation` en cada una. **Eso no demuestra cuota disponible, costos nulos en esta cuenta ni autorización de todas las operaciones reales.** Revise el presupuesto y el tiempo del Learner Lab antes de aplicar.
- `portal/index.html` contiene la interfaz editable en VS Code. `user_data/user_data_red_aula_u3_aws.sh.tftpl` la instala y sirve en cada instancia. La identidad EC2 se obtiene por IMDSv2; la vista local del HTML usa datos de ejemplo y desactiva el botón.
- El botón, tras dos verificaciones y la confirmación exacta del ID, escribe una marca **solo en la instancia que recibe el POST**. Esta responde HTTP 503 en `/health` y `/api/check`. El proceso sigue activo. El ALB la debe marcar no saludable y el ASG con salud `ELB` debe reemplazarla. El botón por sí solo no prueba el reemplazo.
- CloudWatch se usa para consultar métricas nativas de ALB/ASG. El bucket S3 privado es únicamente para CSV pequeños de evidencia; el portal no lo usa para funcionar.

## Crear la carpeta y editar en Visual Studio Code

En la terminal **PowerShell de VS Code**:

```powershell
New-Item -ItemType Directory -Force C:\IaC
git clone --branch feature/u2-aws --single-branch https://github.com/Ypsent1987/lab-red-aula-iac.git C:\IaC\lab-red-aula-iac-u3
Set-Location C:\IaC\lab-red-aula-iac-u3
git switch -c feature/u3-red-aula
code .
```

Esos comandos reproducen el punto de partida. En la grabación se editan en VS Code `variables.tf`, `main.tf`, los módulos, `evidence.tf`, `portal/index.html`, `user_data/user_data_red_aula_u3_aws.sh.tftpl`, `scripts/pipeline-u3.sh`, `scripts/watch-u3.py` y este README. El HTML se puede abrir directamente en el navegador para revisar su diseño; esa vista es una **previsualización**, no una prueba de AWS. Después de editar, comprobar el cambio y crear un commit:

```powershell
terraform fmt -recursive
terraform init -backend=false
terraform validate
git status --short
git diff --check
git add -A
git diff --cached --stat
git commit -m "U3: ejemplo Red Aula con falla local y observacion"
```

El commit documenta el código; **no significa que AWS ya se haya desplegado o verificado**. La rama se publica después con `git push -u origin feature/u3-red-aula`, cuando corresponda mostrarla. La rama U2 y su historial permanecen disponibles en Git.

## Ejecución en AWS CloudShell

En la sesión de preparación CloudShell tenía AWS CLI, pero no `terraform`. Instale una versión compatible con `versions.tf` mediante la documentación oficial de HashiCorp y compruebe `terraform version`. Tras publicar la rama U3, clónela en CloudShell. Use la sesión temporal de AWS Academy y mantenga estado, planes y credenciales fuera de Git.

Defina la dirección **pública de su navegador** como una única IPv4 `/32` para el ALB. Además, obtenga la IP pública de salida de CloudShell para la verificación desde terminal. Se crean una o dos reglas limitadas a esas direcciones. Sustituya la primera dirección por la IP real del navegador:

```bash
export TF_VAR_allowed_http_cidr="SU_IP_PUBLICA/32"
export TF_VAR_observer_http_cidr="$(curl -fsS https://checkip.amazonaws.com | tr -d '\n')/32"
bash scripts/pipeline-u3.sh check
bash scripts/pipeline-u3.sh plan
bash scripts/pipeline-u3.sh apply
bash scripts/pipeline-u3.sh verify
terraform output -raw portal_url
```

`plan` guarda `u3-pipeline.tfplan`. `apply` enseña el plan y solicita `APLICAR`. `verify` comprueba capacidad deseada 2, al menos dos miembros y dos destinos sanos, HTTP 200 en `/api/check` y un plan Terraform sin cambios. Si la sesión, cuota o permiso impide crear recursos, registre el error real y detenga la demostración.

## Ensayo de falla y observación

Antes de pulsar el botón, registre ID iniciales, zonas, salud y fecha UTC. En otra terminal de CloudShell, inicie el observador:

```bash
python3 scripts/watch-u3.py \
  --url "$(terraform output -raw portal_url)" \
  --target-group-arn "$(terraform output -raw target_group_arn)" \
  --seconds 900
```

El observador genera `evidencias/aws/u3-portal-*.csv` (HTTP, identidad y función) y `evidencias/aws/u3-capacity-*.csv` (miembros ASG y destinos). Si cambia la IP de salida de CloudShell o del navegador, actualice el valor `/32`, revise un plan nuevo y aplíquelo antes de repetir; no abra el ALB a Internet completo.

En el navegador, confirme las casillas, pulse **Iniciar falla en esta instancia** y escriba `FALLA <ID>` con el identificador mostrado. Como el ALB puede enviar el POST a otra EC2, la API rechazará con 409 si cambió el ID; consulte el estado y repita tras revisarlo. Observe eventos del ASG, transición del Target Group, ID anterior y nuevo, dos destinos sanos finales y respuestas HTTP del mismo endpoint. Las muestras CSV describen los instantes observados, sin demostrar disponibilidad absoluta entre muestras. Después repita `bash scripts/pipeline-u3.sh verify`.

El portal de ejemplo **no genera carga de CPU** y no configura una política de escalamiento por demanda. Ese trabajo, con evidencia de carga y recuperación separadas, corresponde al caso estudiantil.

## Evidencias y cierre

Los CSV nuevos están ignorados por Git para revisarlos antes de publicarlos. Tras comprobarlos, cópielos a un lugar seguro. Si se usa el bucket privado, la carga es explícita:

```bash
aws s3 cp evidencias/aws/ "s3://$(terraform output -raw evidence_bucket)/" --recursive --exclude "*" --include "u3-*.csv"
```

El bucket tiene `force_destroy = true`: `destroy` elimina sus objetos. Descargue primero la evidencia necesaria. Para cerrar:

```bash
bash scripts/pipeline-u3.sh destroy
terraform state list
aws autoscaling describe-auto-scaling-groups --region us-east-1 --auto-scaling-group-names lab-red-aula-u3-asg
```

Compruebe además EC2, ALB y S3 antes de cerrar la sesión. `destroy` exige escribir `DESTRUIR-U3`. Documente destrucción y verificación con fecha UTC y salida real, después de ejecutarse. El commit del código no acredita por sí mismo el despliegue ni la limpieza.

## Límites del ejemplo

La entrada HTTP está restringida a las IPv4 `/32` del navegador y de CloudShell, pero el tráfico es HTTP sin TLS y el botón no utiliza autenticación individual. Úselo solo en el laboratorio temporal autorizado. La seguridad de producción, los umbrales y la arquitectura del caso evaluado se diseñan por separado.

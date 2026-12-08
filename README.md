# Red Aula U3 — ejemplo docente en AWS

Este proyecto muestra una carga breve de CPU y, en un ensayo separado, una falla de salud **local** con recuperación del portal Red Aula mediante un Application Load Balancer (ALB) y un Auto Scaling Group (ASG). Parte de la rama `feature/u2-aws`; la rama de trabajo es `feature/u3-red-aula`.

El caso evaluado de los estudiantes es distinto. Este ejemplo no implementa una política de escalamiento por CPU.

![LLD del ejemplo docente Red Aula U3](docs/red-aula-u3-lld.png)

El [LLD en formato SVG](docs/red-aula-u3-lld.svg) describe el diseño del ejemplo. El despliegue real se acredita por separado.

## Qué se muestra

- Terraform crea una VPC, dos subredes públicas en `us-east-1a` y `us-east-1b`, grupos de seguridad, un ALB HTTP 80, un Target Group con comprobación `/health`, una plantilla EC2 Amazon Linux 2023 y un ASG con mínimo y deseado 2, y máximo 4.
- El tipo de instancia es `m7i-flex.large` (2 vCPU y 8 GiB). Una comprobación de oferta y un `RunInstances --dry-run` no garantizan cuota, capacidad ni presupuesto para el despliegue real.
- `portal/index.html` contiene la interfaz. `user_data/app.py` contiene el servidor Python; `user_data/user_data_red_aula_u3_aws.sh.tftpl` instala ambos archivos comprimidos en cada instancia. La vista local del HTML usa datos de ejemplo y mantiene los botones desactivados.
- `/api/status` identifica la EC2 que respondió. `/api/group` consulta, desde esa EC2 y con `LabInstanceProfile`, los miembros del ASG y la salud del Target Group. El navegador recibe un resumen, nunca credenciales AWS. Si esa consulta falla, el botón de falla queda desactivado.
- La afinidad del ALB mantiene las solicitudes de una pestaña en el mismo destino. La cookie configurada por 60 segundos renueva su vencimiento con cada solicitud; el refresco de 15 segundos puede mostrar durante mucho tiempo el mismo ID. La sección del grupo muestra ambos destinos por separado.
- **Generar carga CPU** ocupa un vCPU de la instancia que recibe la solicitud durante un máximo de 300 segundos. El portal continúa respondiendo HTTP 200. La carga permite observar `CPUUtilization`, pero no crea una política de escalamiento ni garantiza un porcentaje concreto.
- **Iniciar falla en esta instancia** afecta solo a la instancia que recibe la solicitud. Esta responde HTTP 503 en `/health` y `/api/check`, mientras el proceso web continúa activo. El ALB debe marcar ese destino no saludable y el ASG con salud `ELB` debe reemplazarlo. El botón por sí solo no demuestra el reemplazo.
- CloudWatch permite observar las métricas nativas de EC2, ALB y ASG. Los CSV de evidencia se guardan localmente; el portal no depende de S3.

## Crear la carpeta y editar en Visual Studio Code

En la terminal PowerShell de VS Code:

```powershell
New-Item -ItemType Directory -Force C:\IaC
git clone --branch feature/u2-aws --single-branch https://github.com/Ypsent1987/lab-red-aula-iac.git C:\IaC\lab-red-aula-iac-u3
Set-Location C:\IaC\lab-red-aula-iac-u3
git switch -c feature/u3-red-aula
code .
```

Estos comandos describen el punto de partida de la grabación. Los archivos U3 se editaron en VS Code y se publicaron en la rama `feature/u3-red-aula`. Los commits del código no acreditan por sí solos que AWS haya desplegado los recursos o que las pruebas hayan funcionado.

El HTML puede abrirse directamente en un navegador para revisar el diseño. Esa vista es una **previsualización local**, no una prueba del despliegue AWS.

## Credenciales temporales y ejecución desde VS Code

Inicie AWS Academy Learner Lab. Copie el bloque completo de `AWS Details → AWS CLI → Show` y cárguelo en la terminal PowerShell de esta carpeta:

```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
. .\scripts\start-aws-academy.ps1
aws sts get-caller-identity --query '{Account:Account,Arn:Arn}' --output table
```

No guarde las credenciales en Git. Si abre otra terminal o vence la sesión del laboratorio, vuelva a cargar credenciales temporales.

Obtenga la IPv4 pública de salida. Si el navegador y el observador local usan esa misma salida, ambos valores `/32` pueden coincidir:

```powershell
$publicIp = (Invoke-RestMethod 'https://checkip.amazonaws.com').Trim()
$env:TF_VAR_allowed_http_cidr = "$publicIp/32"
$env:TF_VAR_observer_http_cidr = "$publicIp/32"
Write-Host "Acceso limitado a $publicIp/32"
```

Compruebe que el navegador realmente utiliza esa IP pública. Si cambia, actualice las variables y genere un plan nuevo antes de aplicar.

El recorrido principal utiliza el pipeline PowerShell:

```powershell
.\scripts\pipeline-u3.ps1 check
.\scripts\pipeline-u3.ps1 plan
```

Revise el plan, el presupuesto y el tiempo restante del Learner Lab. `plan` guarda `u3-pipeline.tfplan` y lo muestra. **Después de cualquier cambio en el código, genere un plan nuevo.** Si el plan muestra acciones esperadas, continúe:

```powershell
.\scripts\pipeline-u3.ps1 apply
.\scripts\pipeline-u3.ps1 verify
```

`apply` vuelve a mostrar el plan y exige escribir `APLICAR`. `verify` espera dos miembros sanos del ASG, dos destinos sanos del ALB, HTTP 200 en `/api/check`, respuesta lista de `/api/group` consultada desde EC2 y un plan sin cambios. Si AWS deniega una operación o falta capacidad, conserve el error real y detenga esa etapa.

La compilación de esta versión es `red-aula-u3-002`. Compruébela en el portal después del despliegue. Los permisos de `LabRole` para las consultas AWS se simularon como permitidos; `/api/group` y los registros de la EC2 permiten comprobar su funcionamiento real. El detalle se documenta en el informe de permisos del laboratorio.

En este Learner Lab se observó que una política de la organización permite crear un bucket S3, pero deniega `s3:GetBucketObjectLockConfiguration`. El proveedor Terraform necesita esa lectura para administrar `aws_s3_bucket`. Por eso este **ejemplo docente no crea un bucket S3 con Terraform**. Esto no significa que todas las operaciones de S3 estén bloqueadas ni elimina los requisitos del caso evaluado de los estudiantes.

## Observación de los ensayos

Tras la verificación inicial, obtenga la URL y el ARN del grupo de destinos:

```powershell
$portalUrl = terraform output -raw portal_url
$targetGroupArn = terraform output -raw target_group_arn
```

En **otra terminal PowerShell con credenciales temporales cargadas**, inicie el observador antes de cada ensayo:

```powershell
python .\scripts\watch-u3.py --url $portalUrl --target-group-arn $targetGroupArn --seconds 900
```

Si la terminal nueva no conserva las variables anteriores, vuelva a obtener los outputs allí. El observador genera `evidencias/aws/u3-portal-*.csv` (HTTP, identidad y función) y `evidencias/aws/u3-capacity-*.csv` (miembros ASG y destinos). Use una ventana distinta para la carga y para la falla, y registre sus horas UTC.

Antes de pulsar un botón, registre IDs iniciales, zonas, salud y hora UTC.

### Carga de CPU

Con dos destinos saludables y el observador activo, confirme la casilla y pulse **Generar carga CPU · 5 min**. Escriba `CARGA <ID>` con el ID mostrado. El ALB puede enviar la solicitud a otra EC2; un HTTP 409 exige consultar la identidad actual antes de repetir.

Registre el ID que aceptó la carga y la hora UTC. Solo se carga un vCPU de esa instancia, durante un máximo de cinco minutos. Espere a que termine antes del ensayo de falla.

Consulte `CPUUtilization` de esa EC2 en CloudWatch y conserve lecturas anteriores y posteriores con horas UTC. El monitoreo básico puede mostrar los datos con retraso. [AWS explica la granularidad básica y detallada](https://docs.aws.amazon.com/autoscaling/ec2/userguide/enable-as-instance-metrics.html). **Que el ASG permanezca en 2 es esperado:** este ejemplo no define escalamiento por CPU.

### Falla controlada

El portal solo habilita la falla si AWS confirma al menos dos instancias `InService/Healthy` que también son destinos `healthy`. El servidor vuelve a consultar AWS justo antes de aceptar el POST. El resultado de la solicitud permanece visible durante los refrescos. Esta comprobación no es un bloqueo atómico entre dos navegadores que actúen simultáneamente; ejecute el ensayo con un operador a la vez.

Con el observador activo, confirme las casillas, pulse **Iniciar falla en esta instancia** y escriba `FALLA <ID>`. Si el ALB envía el POST a otra EC2, la API puede responder HTTP 409; consulte el ID actual antes de repetir.

Observe la transición de salud del Target Group, los eventos del ASG, el ID anterior y el nuevo, el regreso a dos destinos saludables y las respuestas HTTP del portal. Los CSV muestran instantes observados; no demuestran disponibilidad absoluta entre muestras.

Después de la recuperación:

```powershell
.\scripts\pipeline-u3.ps1 verify
```

La política de escalamiento por demanda, sus alarmas y su evidencia de aumento y reducción de capacidad corresponden al caso evaluado de los estudiantes, por separado de esta falla de salud.

## Evidencias y cierre

Los CSV nuevos están ignorados por Git para poder revisarlos antes de publicarlos. Guarde una copia local de los archivos necesarios fuera de la carpeta que vaya a destruir. No suba credenciales, `terraform.tfstate`, copias de estado ni archivos `.tfplan` a Git.

Cuando haya terminado las pruebas, cierre el laboratorio desde la misma terminal con credenciales:

```powershell
.\scripts\pipeline-u3.ps1 destroy
terraform state list
aws autoscaling describe-auto-scaling-groups --region us-east-1 --auto-scaling-group-names lab-red-aula-u3-asg
```

`destroy` exige escribir `DESTRUIR-U3`. Compruebe además EC2 y ALB en AWS. Registre la destrucción y su comprobación con fecha UTC y salida real.

Antes del commit final, revise los cambios:

```powershell
git status --short
git diff --check
git diff --stat
```

Seleccione solo código y documentación que correspondan. La rama U3 ya fue publicada; los cambios posteriores requieren un nuevo commit y `git push`.

## CloudShell como alternativa

`scripts/pipeline-u3.sh` ofrece las mismas etapas para Bash en CloudShell. Necesita Terraform instalado allí y credenciales válidas. CloudShell no evita las restricciones IAM ni las políticas de la organización. El recorrido de esta grabación se realiza desde VS Code con `pipeline-u3.ps1`.

## Límites del ejemplo

La entrada HTTP al ALB se restringe a las IPv4 `/32` autorizadas, pero el tráfico usa HTTP sin TLS y los botones no tienen autenticación individual. Utilice este ejemplo solo en el laboratorio temporal autorizado. La seguridad de producción y la arquitectura del caso evaluado se diseñan por separado.

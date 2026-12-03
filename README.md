# Red Aula U2 — infraestructura como código

Proyecto de la Unidad 2 de **Automatización de Infraestructura con IaC**. El repositorio contiene la implementación AWS del portal Red Aula, un pipeline local de PowerShell y registros de la actualización y recuperación.

**Estado de la entrega:** la prueba AWS v1 → v2 → v1 está ejecutada y verificada. El despliegue y las evidencias de Azure, la ficha PDF, el ZIP final y la limpieza de recursos siguen pendientes. Por ello, este repositorio aún no representa la evaluación U2 completa.

## Entorno de ejecución

- Visual Studio Code con terminal PowerShell en Windows.
- Terraform y AWS CLI.
- AWS Academy Learner Lab, región `us-east-1`.
- Credenciales temporales cargadas en cada terminal mediante `scripts/start-aws-academy.ps1`. No se guardan en Git.

## Infraestructura AWS

Terraform organiza los recursos en módulos de red, cómputo, grupo de Auto Scaling y balanceador. El grupo usa dos zonas de disponibilidad, capacidad base de **2 instancias**, capacidad máxima de **3** y una plantilla de lanzamiento versionada. El portal se consulta mediante el nombre DNS del balanceador, obtenido con:

```powershell
terraform output -raw portal_url
```

El DNS es el endpoint de la prueba; las IP del balanceador no se consideran fijas.

## Pipeline local

El archivo `scripts/pipeline-u2.ps1` se ejecuta desde la raíz del proyecto en la terminal de Visual Studio Code:

```powershell
.\scripts\pipeline-u2.ps1 -Stage Check
.\scripts\pipeline-u2.ps1 -Stage Plan
.\scripts\pipeline-u2.ps1 -Stage Apply
.\scripts\pipeline-u2.ps1 -Stage Rollout -ExpectedVersion v2
.\scripts\pipeline-u2.ps1 -Stage Verify -ExpectedVersion v2
```

`Check` revisa formato y validez. `Plan` guarda un plan local. `Apply` exige escribir `APLICAR` para ejecutar ese plan. `Rollout` exige escribir `REEMPLAZAR`, aumenta temporalmente la capacidad a 3 y sustituye las instancias anteriores una por una, esperando capacidad saludable. `Verify` comprueba versión y función del portal, capacidad y reconciliación de Terraform.

Para la recuperación se cambian en `variables.tf` los valores `portal_version` y `build_ref` a `v1` y `red-aula-u2-v1-001`. Luego se repiten `Plan`, `Apply`, `Rollout -ExpectedVersion v1` y `Verify -ExpectedVersion v1`.

AWS Academy denegó `autoscaling:StartInstanceRefresh`. Por esa restricción se utilizó el reemplazo escalonado controlado por el pipeline local. La aceptación de esta adaptación como evidencia equivalente debe confirmarse con el docente.

## Observación de la recuperación AWS

Durante la recuperación del **3 de diciembre de 2026** se mantuvieron activos `scripts/watch-portal.ps1` y `scripts/watch-capacity.ps1`. Los registros íntegros de esa ejecución están en `evidencias/aws/`:

- `red-aula-u2-20261203-140536.csv`: 1.205 muestras entre 17:05:36 y 17:50:47 UTC. Todas registraron HTTP 200 y comprobación funcional `ok`; no registraron errores. La separación máxima entre muestras fue 5,04 s. La última respuesta v2 fue a las 17:35:58 UTC; después se registraron 389 respuestas v1.
- `red-aula-u2-capacity-20261203-141409.csv`: 180 muestras entre 17:14:11 y 17:52:22 UTC, sin errores. En los instantes observados hubo al menos 2 instancias sanas y 2 destinos sanos. La separación máxima fue 13,09 s. El estado final fue capacidad deseada 2, plantilla 5 y dos instancias sanas en zonas distintas.

Estos registros respaldan los instantes observados; **no demuestran disponibilidad absoluta entre muestras**. El pipeline terminó el reemplazo a v1 y `Verify -ExpectedVersion v1` confirmó HTTP 200, función correcta y un plan Terraform **“No changes”**.

## Trazabilidad Git

- `1c18bf7`: pipeline local y configuración v2. La actualización v2 se ejecutó y verificó antes de registrar este commit.
- `c3b8b50`: configuración planificada para recuperar v1. En esta ejecución, `Apply` ocurrió antes de este commit y `Rollout` después; la ficha de evidencias debe conservar ese orden real.
- El commit de documentación y registros se identificará después de revisar y guardar este README.

La ficha técnica debe relacionar cada ejecución con su fecha UTC, versión, endpoint, instancias, plan, autorización y resultado. No se debe presentar una captura aislada como prueba de toda la ventana de observación.

## Protección de archivos y cierre

`.gitignore` excluye credenciales, claves privadas, archivos de estado y planes binarios de Terraform. Antes de publicar o crear el ZIP, se debe revisar el contenido preparado en Git. La limpieza de AWS y Azure debe ejecutarse y verificarse por separado **después** de conservar las evidencias necesarias.
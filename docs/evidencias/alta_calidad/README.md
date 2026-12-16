# Evidencias en alta calidad

Capturas del despliegue en AWS CloudShell (15-dic-2026). Cada imagen muestra el comando ejecutado y su resultado.

| Archivo | Contenido |
|---|---|
| 01a_version_fmt_validate.png | terraform version, fmt y validate |
| 01b_terraform_test_12_passed.png | terraform test: 12 passed, 0 failed |
| 02a_backend_s3_dynamodb.png | Backend S3 (versionado, cifrado, bloqueo publico) y tabla DynamoDB |
| 02b_terraform_init_backend_s3.png | terraform init con backend S3 |
| 03_plan_dev_47_recursos.jpg | terraform plan: 47 to add |
| 04_apply_dev_47_recursos.jpg | terraform apply: 47 added |
| 05_state_list_remoto_53.png | Estado remoto en S3 y terraform state list (53) |
| 06a_terraform_output_parte1.png | terraform output (parte 1, sin secretos) |
| 06b_terraform_output_parte2.png | terraform output (parte 2) |
| 07_http_200_alb_web_y_api.png | curl a los ALB: HTTP 200 y balanceo entre backends |
| 08a_inventario_vpc_ec2_alb_targets.png | Inventario AWS CLI: VPC, EC2, ALB y targets |
| 08b_inventario_rds_sg_ssm_cloudwatch.png | Inventario AWS CLI: RDS, Security Groups, SSM y CloudWatch |
| 09a_drift_cambio_manual_tags_vpc.png | Drift: cambio manual de tags de la VPC |
| 09b_drift_detectado_refresh_only.png | Drift detectado con terraform plan -refresh-only |
| 09c_plan_correccion_drift.png | Plan de correccion: 1 to change |
| 10_drift_corregido_sin_cambios.png | Apply de la correccion y plan sin cambios |
| 11_destroy_dev_47_recursos.png | terraform destroy: 47 destroyed; backend se conserva |

# Deploying Trip Planner to EKS

Two Deployments (`web`, `api`) behind one ALB Ingress. Only `web` is public; it
proxies `/api/v1` and `/uploads` to `api` over cluster-internal DNS. Mongo is
external (Atlas); images go to Cloudinary so pods stay stateless.

```
Internet ─► ALB (Ingress) ─► web (Next.js) ─► api (Express) ─► Atlas
                                           └─► Cloudinary (images)
```

## Prerequisites
- An EKS cluster and `kubectl` pointed at it (`aws eks update-kubeconfig --name <cluster> --region <region>`)
- The **AWS Load Balancer Controller** installed (for the ALB Ingress)
- Two **ECR** repos: `trip-planner-api`, `trip-planner-web`
- A **MongoDB Atlas** cluster reachable from the EKS node egress (Atlas → Network Access → allow the NAT gateway IP, or 0.0.0.0/0 for a test)

## 1. Build & push images to ECR
```bash
ACCOUNT=123456789012
REGION=eu-west-1
REGISTRY=$ACCOUNT.dkr.ecr.$REGION.amazonaws.com

aws ecr get-login-password --region $REGION | docker login --username AWS --password-stdin $REGISTRY
aws ecr create-repository --repository-name trip-planner-api --region $REGION || true
aws ecr create-repository --repository-name trip-planner-web --region $REGION || true

docker build -t $REGISTRY/trip-planner-api:latest ./trip-planner-api
docker build -t $REGISTRY/trip-planner-web:latest ./trip-planner-web
docker push $REGISTRY/trip-planner-api:latest
docker push $REGISTRY/trip-planner-web:latest
```

## 2. Edit the manifests
- In `api.yaml` and `web.yaml`, replace `<ACCOUNT>.dkr.ecr.<REGION>` with your registry.
- In `config.yaml`, set `API_PUBLIC_URL` / `CLIENT_ORIGIN` to your public URL.
- In `ingress.yaml`, set `host` to your domain (or remove it to use the ALB DNS name), and add the ACM cert annotations for HTTPS.

## 3. Create namespace + secrets
```bash
kubectl apply -f k8s/namespace.yaml

kubectl -n trip-planner create secret generic api-secrets \
  --from-literal=MONGODB_URI='mongodb+srv://USER:PASS@cluster0.yalgvgy.mongodb.net/trip-planner?retryWrites=true&w=majority' \
  --from-literal=JWT_ACCESS_SECRET="$(openssl rand -hex 32)" \
  --from-literal=JWT_REFRESH_SECRET="$(openssl rand -hex 32)" \
  --from-literal=GEMINI_API_KEY='...' \
  --from-literal=CLOUDINARY_CLOUD_NAME='...' \
  --from-literal=CLOUDINARY_API_KEY='...' \
  --from-literal=CLOUDINARY_API_SECRET='...'
```
(Do **not** apply the Secret block in `config.yaml` with real values — it's a template.)

## 4. Deploy
```bash
kubectl apply -f k8s/config.yaml   # ConfigMap (skip/replace the Secret template)
kubectl apply -f k8s/api.yaml
kubectl apply -f k8s/web.yaml
kubectl apply -f k8s/ingress.yaml
```

## 5. Verify
```bash
kubectl -n trip-planner get pods,svc,ingress
kubectl -n trip-planner logs deploy/trip-planner-api   # expect: [db] connected to trip-planner
kubectl -n trip-planner get ingress trip-planner       # ADDRESS = the ALB DNS name
```
Point your domain's DNS at the ALB (or open the ALB DNS name directly).

## Updating after a code change
```bash
docker build -t $REGISTRY/trip-planner-web:v2 ./trip-planner-web && docker push $REGISTRY/trip-planner-web:v2
kubectl -n trip-planner set image deploy/trip-planner-web web=$REGISTRY/trip-planner-web:v2
```
(Use real version tags, not `latest`, so rollouts are deterministic.)

## Notes / gotchas
- **Uploads must use Cloudinary.** Pod disks are ephemeral and there are multiple
  replicas, so local `./uploads` would lose files and be inconsistent. (Leaving
  Cloudinary empty + a single replica + an EBS PVC also works but isn't recommended.)
- **Cookies:** `COOKIE_SECURE=true` requires HTTPS on the ALB (ACM cert).
- **Atlas access:** the pods connect via the cluster's NAT egress IP — allow it in Atlas.
- **Scaling:** JWT auth is stateless, so you can raise `replicas` freely. The in-memory
  rate limiter becomes per-pod; use a shared store (Redis) only if you need global limits.

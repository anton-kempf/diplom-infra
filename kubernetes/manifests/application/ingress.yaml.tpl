---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: diplom-app
  namespace: diplom-app
  labels:
    app.kubernetes.io/name: diplom-app
    app.kubernetes.io/part-of: diplom
spec:
  ingressClassName: nginx
  rules:
    - host: app.${PUBLIC_IP}.sslip.io
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: diplom-app
                port:
                  number: 80

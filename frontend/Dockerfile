# O build usa a arquitetura nativa porque o resultado do React é estático.
FROM --platform=$BUILDPLATFORM node:18.17.0-alpine AS build
WORKDIR /app

COPY frontend/package.json frontend/package-lock.json ./
ENV CYPRESS_INSTALL_BINARY=0
RUN npm ci

COPY frontend/ ./
ARG REACT_APP_BACKEND_URL=/api
ENV REACT_APP_BACKEND_URL=$REACT_APP_BACKEND_URL
RUN npm run build

FROM nginx:1.28-alpine AS runtime

ARG VERSION=1.0.0
ARG SOURCE_URL=https://github.com/alanThiago/guess-game-kubernets

LABEL org.opencontainers.image.title="Guess Game Frontend" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.source="${SOURCE_URL}"

# No Kubernetes, o proxy do NGINX será fornecido por um ConfigMap.
COPY --from=build /app/build /usr/share/nginx/html

EXPOSE 80

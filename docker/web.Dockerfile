# Tooby web (client-only) served by nginx.
#
# Build the web app first, then the image (from the project root):
#   flutter build web --release
#   docker build --platform linux/amd64 -f docker/web.Dockerfile -t <image>:<tag> .
FROM nginx:alpine

COPY docker/nginx-web.conf /etc/nginx/conf.d/default.conf
COPY build/web /usr/share/nginx/html

EXPOSE 80

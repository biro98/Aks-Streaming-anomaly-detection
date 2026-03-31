FROM node:22-slim AS build
WORKDIR /app
COPY services/dashboard/package.json services/dashboard/package-lock.json* ./
RUN npm ci --ignore-scripts
COPY services/dashboard/ .
RUN npm run build

FROM nginx:1.27-alpine
RUN addgroup -S app && adduser -S app -G app \
    && mkdir -p /var/cache/nginx/client_temp \
                /var/cache/nginx/proxy_temp \
                /var/cache/nginx/fastcgi_temp \
                /var/cache/nginx/uwsgi_temp \
                /var/cache/nginx/scgi_temp \
    && chown -R app:app /var/cache/nginx \
    && chown -R app:app /var/run \
    && chown -R app:app /etc/nginx/conf.d \
    && sed -i 's|/run/nginx.pid|/tmp/nginx.pid|' /etc/nginx/nginx.conf
COPY --from=build /app/dist /usr/share/nginx/html
COPY services/dashboard/nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 8080
USER app
CMD ["nginx", "-g", "daemon off;"]

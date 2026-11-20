# Build the console with the public server URLs baked in, serve with nginx.
FROM node:20-alpine AS build
WORKDIR /web
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
ARG VITE_API
ARG VITE_WS
ARG VITE_ANALYTICS_API
ENV VITE_API=$VITE_API VITE_WS=$VITE_WS VITE_ANALYTICS_API=$VITE_ANALYTICS_API
RUN npm run build

FROM nginx:1.27-alpine
COPY --from=build /web/dist /usr/share/nginx/html
RUN printf 'server { listen 80; root /usr/share/nginx/html; location / { try_files $uri /index.html; } }\n' \
    > /etc/nginx/conf.d/default.conf
EXPOSE 80

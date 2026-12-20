# ---- build stage: next build ----
FROM docker.io/library/node:20-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
# API_URL is read at runtime (proxy rewrites), not needed at build time.
RUN npm run build

# ---- runtime stage: next start ----
FROM docker.io/library/node:20-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production
# Copy the full built app (keeps node_modules incl. sharp for image optimization).
COPY --from=build /app ./
USER node
EXPOSE 3000
CMD ["npm", "start"]

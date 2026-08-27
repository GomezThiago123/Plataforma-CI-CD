'use strict';

const express = require('express');
const client = require('prom-client');
const { getRedisClient } = require('./redisClient');

const app = express();
const PORT = process.env.PORT || 3000;
const SERVICE_NAME = process.env.SERVICE_NAME || 'ejemplo-servicio';

// --- Métricas Prometheus ---
const register = new client.Registry();
register.setDefaultLabels({ service: SERVICE_NAME });
client.collectDefaultMetrics({ register });

const httpRequestsTotal = new client.Counter({
  name: 'http_requests_total',
  help: 'Total de requests HTTP recibidas',
  labelNames: ['method', 'route', 'status'],
  registers: [register],
});

const visitCounterErrors = new client.Counter({
  name: 'broker_errors_total',
  help: 'Errores al comunicarse con el broker (Redis)',
  registers: [register],
});

app.use((req, res, next) => {
  res.on('finish', () => {
    httpRequestsTotal.inc({ method: req.method, route: req.path, status: res.statusCode });
  });
  next();
});

// Health check: usado por el pipeline (verify_staging) y por Prometheus/orquestador
app.get('/health', (_req, res) => {
  res.status(200).json({ status: 'ok', service: SERVICE_NAME, uptime: process.uptime() });
});

// Readiness: valida además la dependencia del broker
app.get('/ready', async (_req, res) => {
  try {
    const redis = await getRedisClient();
    await redis.ping();
    res.status(200).json({ status: 'ready', broker: 'up' });
  } catch (err) {
    res.status(503).json({ status: 'not-ready', broker: 'down', error: err.message });
  }
});

// Endpoint de negocio de ejemplo: cuenta visitas usando Redis como broker/estado compartido
app.get('/visitas', async (_req, res) => {
  try {
    const redis = await getRedisClient();
    const total = await redis.incr('visitas_totales');
    res.status(200).json({ visitas: total });
  } catch (err) {
    visitCounterErrors.inc();
    res.status(500).json({ error: 'no se pudo contactar al broker', detail: err.message });
  }
});

// Métricas para scrape de Prometheus
app.get('/metrics', async (_req, res) => {
  res.set('Content-Type', register.contentType);
  res.end(await register.metrics());
});

if (require.main === module) {
  app.listen(PORT, () => {
    console.log(`[${SERVICE_NAME}] escuchando en puerto ${PORT}`);
  });
}

module.exports = app;

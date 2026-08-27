'use strict';

const { createClient } = require('redis');

const REDIS_URL = process.env.REDIS_URL || 'redis://localhost:6379';

let client;
let connecting;

/**
 * Devuelve un cliente Redis conectado (broker interno del servicio).
 * Si Redis no está disponible, el error se propaga para que el caller
 * decida (por ejemplo, degradar el endpoint en vez de caerse).
 */
async function getRedisClient() {
  if (client && client.isOpen) return client;

  if (!connecting) {
    client = createClient({ url: REDIS_URL });
    client.on('error', (err) => {
      console.error(`[redis] error de conexión: ${err.message}`);
    });
    connecting = client.connect().then(() => client);
  }

  return connecting;
}

module.exports = { getRedisClient, REDIS_URL };

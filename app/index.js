const express = require('express');
const { Pool } = require('pg');
const os = require('os');

const app = express();
const port = process.env.PORT || 8080;

const pool = new Pool({
  host: process.env.DB_HOST,
  port: 6432,
  database: process.env.DB_NAME,
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  ssl: {
    rejectUnauthorized: false,
  },
});

app.get('/', async (req, res) => {
  let dbStatus = 'ERROR: Не удалось подключиться';
  let statusClass = 'err';

  try {
    const client = await pool.connect();
    const result = await client.query('SELECT version()');
    const version = result.rows[0].version;
    client.release();

    dbStatus = `OK — ${version.split(' ')[0]} ${version.split(' ')[1]}`;
    statusClass = 'ok';
  } catch (err) {
    dbStatus = `ERROR: ${err.message}`;
    console.error('DB Error:', err.message);
  }

  res.send(`<!doctype html>
<html>
<head>
  <meta charset="utf-8">
  <title>Lab App</title>
  <style>
    body { font-family: sans-serif; max-width: 600px; margin: 40px auto; padding: 0 20px; }
    .ok { color: green; }
    .err { color: red; }
  </style>
</head>
<body>
  <h1> Yandex Cloud</h1>
  <p><b>Hostname:</b> ${os.hostname()}</p>
  <p><b>DB Host:</b> ${process.env.DB_HOST}</p>
  <p><b>DB Name:</b> ${process.env.DB_NAME}</p>
  <p><b>DB Status:</b> <span class="${statusClass}">${dbStatus}</span></p>
  <p><b>Deployed via CI/CD</b></p>
</body>
</html>`);
});

app.get('/health', (req, res) => res.send('OK'));

app.listen(port, '0.0.0.0', () => {
  console.log(`App listening on port ${port}`);
});
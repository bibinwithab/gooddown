// PM2 process file for the gooddown Node/Express server.
//
// Usage (one-time, on the deploy host, as Administrator):
//   npm i -g pm2 pm2-windows-startup pm2-logrotate
//   pm2-startup install
//   pm2 set pm2-logrotate:max_size 10M
//   pm2 set pm2-logrotate:retain 14
//
//   cd <repo>\backend
//   pm2 start ecosystem.config.cjs --env production
//   pm2 save
//
// After this, the app starts on boot and restarts on crash.
// Normal day-to-day commands:
//   pm2 status
//   pm2 logs gooddown
//   pm2 reload gooddown      # zero-downtime restart after a deploy
//   pm2 restart gooddown     # hard restart
//   pm2 stop gooddown

module.exports = {
  apps: [
    {
      name: "gooddown",
      script: "server.js",
      cwd: __dirname,
      instances: 1,
      exec_mode: "fork",
      autorestart: true,
      watch: false,
      max_memory_restart: "400M",
      // Retry loop guard: if the process crashes >10 times within 10s window,
      // PM2 stops trying — prevents a tight crash loop from burning CPU.
      min_uptime: "10s",
      max_restarts: 10,
      restart_delay: 2000,
      env: {
        NODE_ENV: "production",
        PORT: 4000,
      },
      error_file: "./logs/err.log",
      out_file: "./logs/out.log",
      merge_logs: true,
      time: true,
    },
  ],
};

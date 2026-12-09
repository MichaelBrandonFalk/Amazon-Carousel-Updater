const fs = require('node:fs');
const path = require('node:path');
const { checkVersion } = require('./check_version.cjs');
const version = checkVersion(fs.readFileSync(path.join(__dirname, '../VERSION'), 'utf8'), require('../package.json').version);
const output = process.argv[2] || path.join(__dirname, '../.build/app-version.json');
fs.mkdirSync(path.dirname(output), { recursive: true });
fs.writeFileSync(output, JSON.stringify({ appId: 'amazon-carousel-updater', version }, null, 2) + '\n');

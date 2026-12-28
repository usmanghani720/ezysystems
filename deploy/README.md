# Deploying

Each server (instance) has a file in `deploy/instances/<name>.env` with its gcloud
project, zone, VM name and domain. Every script takes the instance name first; run
any script without one to see the list.

| Instance | Domain        | Project          | VM               |
|----------|---------------|------------------|------------------|
| invisoro | invisoro.com  | bayoudigital-app | bayoudigital-web |
| bizeross | bizeross.com  | usman-515106     | bayoudigital-web |
| omnizord | omnizord.com  | omnizord         | bayoudigital-web |
| octarinous | octarinous.com | octarinous       | bayoudigital-web |
| xpertizier | xpertizier.com | xpertizier       | bayoudigital-web |
| nocticloud | nocticloud.com | nocticloud       | bayoudigital-web |

## Everyday

```bash
git add -A && git commit -m "..."        # new files must be tracked or deploy refuses

./deploy/deploy.sh bizeross              # deploy to one instance
./deploy/deploy.sh all                   # deploy to every instance, one after another

./deploy/status.sh                       # which revision each instance runs
./deploy/rails.sh bizeross shipping:backfill
./deploy/rails.sh bizeross console
./deploy/logs.sh bizeross                # last 200 log lines (add -f to follow)
./deploy/ssh.sh bizeross                 # shell on the VM
./deploy/diagnose.sh bizeross            # speed/health report
./deploy/update_stripe_keys.sh bizeross  # change that instance's Stripe keys
./deploy/pull_env.sh bizeross .env.bizeross  # download that instance's settings
./deploy/push_env.sh bizeross            # upload .env.bizeross to it + restart
```

Rollback: `./deploy/ssh.sh bizeross`, then
`sudo ln -sfn /var/www/bayoudigital/releases/<older> /var/www/bayoudigital/current && sudo systemctl restart bayoudigital-puma`
(the last 5 releases are kept).

## Adding a new instance

1. `cp deploy/instances/_template.env deploy/instances/<name>.env` and fill it in.
2. `./deploy/create_vm.sh <name>` - creates the VM, static IP and firewall rules (prints the IP).
3. Point the domain's DNS A record at that IP.
4. Create that site's production settings as `.env.<name>` (git-ignored). Easiest is to copy
   an existing server's and change the domain/brand values:
   `./deploy/pull_env.sh bizeross .env.<name>`, then edit `WEBSITE_URL`, `SUCCESS_URL`,
   `CANCEL_URL`, `REDIRECT_URL`, `CUSTOMER_CREATION_SUCCESS`, `WEBSITE_NAME`, etc.
   Then `./deploy/setup.sh <name>` - installs Ruby, Postgres, nginx and uploads `.env.<name>`
   as the server's `shared/.env` (it refuses a file that still points at localhost).
5. `./deploy/deploy.sh <name>`
6. HTTPS: `./deploy/ssh.sh <name>`, then
   `sudo apt-get install -y certbot python3-certbot-nginx && sudo certbot --nginx -d example.com -d www.example.com`.

Each VM has its own Postgres database, so `ENABLE_CRON=1` is right unless an instance
is pointed at another instance's database.

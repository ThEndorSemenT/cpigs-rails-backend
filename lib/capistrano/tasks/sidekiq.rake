namespace :sidekiq do
  desc "Restart the Sidekiq systemd user service"
  task :restart do
    on roles(:app) do
      execute :systemctl, "--user", "restart",
              "#{fetch(:application)}_sidekiq_#{fetch(:stage)}"
    end
  end
end

after "deploy:published", "sidekiq:restart"

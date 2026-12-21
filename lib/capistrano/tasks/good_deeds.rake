namespace :good_deeds do
  desc "Upload the frontend's deeds archive and import it (FRONTEND=path/to/frontend repo)"
  task :import do
    frontend = File.expand_path(ENV.fetch("FRONTEND"))
    archive = File.join(frontend, "ui/components/homepage/archive.json")
    pictures = File.join(frontend, "public/good-deeds")
    abort "No archive in #{frontend} (is it on the branch that has it?)" unless File.file?(archive) && File.directory?(pictures)

    on primary(:app) do
      remote = shared_path.join("tmp/good-deeds-import").to_s
      execute :rm, "-rf", remote
      execute :mkdir, "-p", remote
      upload! archive, "#{remote}/archive.json"
      upload! pictures, remote, recursive: true

      within current_path do
        with rails_env: fetch(:rails_env) do
          info capture(:rake, "good_deeds:import", "ARCHIVE=#{remote}/archive.json", "PUBLIC_DIR=#{remote}")
        end
      end

      execute :rm, "-rf", remote
    end
  end
end

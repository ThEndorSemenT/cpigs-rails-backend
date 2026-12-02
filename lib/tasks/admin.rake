namespace :admin do
  desc "Create a back-office user: admin:create[email,password] (password is generated and printed when omitted)"
  task :create, %i[email password] => :environment do |_t, args|
    email    = args[:email].to_s.strip
    abort "Usage: rake admin:create[email,password]" if email.blank?

    generated = args[:password].blank?
    password  = generated ? SecureRandom.base58(20) : args[:password]

    admin = AdminUser.new(email: email, password: password, password_confirmation: password)
    abort "Could not create admin: #{admin.errors.full_messages.to_sentence}" unless admin.save

    puts "Created admin #{admin.email}"
    puts "Generated password (shown once, change it after signing in): #{password}" if generated
  end
end

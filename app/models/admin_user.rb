# Back-office user (email + password). Created via `rake admin:create[email]`;
# there is no public registration or mailer-based password reset.
class AdminUser < ApplicationRecord
  devise :database_authenticatable, :rememberable, :validatable,
         :trackable, :timeoutable, :lockable
end

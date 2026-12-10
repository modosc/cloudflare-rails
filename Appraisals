appraise 'rails-7.2' do
  # rails < 8.1 passes quirks_mode to JSON.generate, which json 3 removed
  gem 'json', '< 3'
  gem 'rails', '~> 7.2.0'
end

appraise 'rails-8.0' do
  gem 'json', '< 3'
  gem 'rails', '~> 8.0.2'
end

appraise 'rails-8.1' do
  gem 'rails', '~> 8.1.0'
end

appraise 'rails-edge' do
  gem 'rails', github: 'rails/rails'
end

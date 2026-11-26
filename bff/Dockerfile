# build context: bff/
FROM ruby:3.4-slim
ENV RAILS_ENV=production LANG=C.UTF-8
WORKDIR /app
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends build-essential libpq-dev libyaml-dev curl && rm -rf /var/lib/apt/lists/*
COPY Gemfile Gemfile.lock ./
RUN bundle install --jobs 4 && rm -rf ~/.bundle/cache
COPY . .
RUN mkdir -p log tmp && chmod +x bin/* && useradd -u 10001 -m rails && chown -R rails /app/log /app/tmp
USER rails
EXPOSE 3000
ENTRYPOINT ["/app/bin/docker-entrypoint"]
CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]

# Changelog

## 1.2.2

- Security: on Ansekai-Native 1.2.2, `insecure_tls` skips the check of a certificate only for localhost and 127.x, any other host is checked; a game given over HTTPS never takes a home over plain HTTP.

## 1.2.1

- Security: on Ansekai-Native 1.2.1, the session file is written for the user of the machine alone and a UDP link proves a new network of the device to the server.
- CI: the workflows only read by default, a job that publishes asks for more itself, and no checkout leaves its token for the steps after it, so a script of a dependency can't take it.
- The README lists `get_content_language()` and `get_content_version()`.

## 1.2.0

- Content: `load_content(language)` gets the texts and remote config the panel published, `text(key, params)` and `config(key, fallback)` read them. On Ansekai-Native 1.2.0.

## 1.1.0

- Google sign in: `google(id_token)` signs in with the ID token the game got from Google, `upgrade_google(id_token)` gives a guest the Google account and keeps its id. On Ansekai-Native 1.1.0.

Earlier versions are on the releases page of GitHub.

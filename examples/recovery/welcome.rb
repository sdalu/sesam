# frozen_string_literal: true

require "sinatra/base"

# The page a recovery link opens (/welcome#TOKEN), answered to a caller
# not signed in: another application, mounted beside RecoveryApp in
# config.ru (`map`), which sesam does not gate. The token stays after
# the `#`, never sent to the server; the page asks whose it is
# (POST /session/invite/check {token}) and spends it on the password
# typed (POST /session/invite {token, password}).
class WelcomePage < Sinatra::Base
    PAGE = <<~HTML
        <!doctype html>
        <meta charset="utf-8">
        <title>A new password</title>
        <form>
          <p id="who"></p>
          <input name="password" type="password" autocomplete="new-password">
          <button>Set the password</button>
        </form>
        <script>
          const token = location.hash.slice(1);
          const post = (path, body) => fetch(path, {
            method: "POST", headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ token, ...body }) });
          post("/session/invite/check").then(r => r.json()).then(r => {
            document.getElementById("who").textContent = r.data?.name ?? "";
          });
          document.querySelector("form").onsubmit = event => {
            event.preventDefault();
            post("/session/invite", { password: event.target.password.value })
              .then(r => { if (r.ok) location.href = "/"; });
          };
        </script>
    HTML

    get("/") { PAGE }
end

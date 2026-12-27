# Helix configuration

Add this to your `languages.toml`:

```toml
[language-server.jails]
command = "/path/to/jails"

[[language]]
name = "jai"
scope = "source.jai"
file-types = ["jai"]
roots = ["jails.json", "build.jai", "first.jai"]
language-servers = ["jails"]
comment-token = "//"
```

# Neovim configuration

Requires Neovim 0.10 or newer. Add this to your `init.lua`:

```lua
vim.filetype.add({ extension = { jai = "jai" } })
vim.api.nvim_create_autocmd("FileType", {
  pattern = "jai",
  callback = function(args)
    vim.lsp.start({
      name = "jails",
      cmd = { "/path/to/jails" },
      root_dir = vim.fs.root(args.buf, { "jails.json", "build.jai", "first.jai", ".git" }),
    })
  end,
})
```

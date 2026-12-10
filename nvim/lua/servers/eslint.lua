-- Code actions + auto-fix with <leader>ca
-- lspconfig's eslint already gates on an eslint config in the tree (flat or
-- eslintrc) and resolves the root from lockfiles; it registers `htmlangular`
-- but not plain `html`, which is what Angular templates are. Adding `html`
-- lets projects that lint templates (@angular-eslint) get diagnostics here.
return {
  filetypes = {
    "javascript",
    "javascriptreact",
    "typescript",
    "typescriptreact",
    "vue",
    "svelte",
    "astro",
    "htmlangular",
    "html",
  },
  settings = {
    workingDirectories = { mode = "auto" },
  },
}

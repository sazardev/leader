-- Parsers declared in lua/languages/ (`treesitter` field).
return {
  "nvim-treesitter/nvim-treesitter",
  opts = {
    ensure_installed = require("languages").treesitter(),
  },
  config = function(_, opts)
    -- The new nvim-treesitter API ("main" branch) NO longer installs by itself the
    -- parsers listed in ensure_installed inside .setup(): you must request it
    -- explicitly with .install(). It also requires the `tree-sitter` binary
    -- (`tree-sitter-cli` package) on the system, not just a C compiler.
    require("nvim-treesitter").setup {}
    -- install() counts a language as installed from its parser .so alone
    -- (config.get_installed), so a parser installed before the "main" branch
    -- never got its queries linked into site/queries: query.get_files finds
    -- no highlights and the highlighter paints nothing. Force-install those
    -- (only when the plugin ships the query under runtime/queries).
    local installed = require("nvim-treesitter.config").get_installed "parsers"
    local heal = {}
    for _, lang in ipairs(opts.ensure_installed) do
      if
        vim.tbl_contains(installed, lang)
        and #vim.treesitter.query.get_files(lang, "highlights") == 0
        and #vim.api.nvim_get_runtime_file("runtime/queries/" .. lang .. "/highlights.scm", true) > 0
      then
        heal[#heal + 1] = lang
      end
    end
    if #heal > 0 then
      require("nvim-treesitter").install(heal, { force = true })
    end
    require("nvim-treesitter").install(opts.ensure_installed)
  end,
}

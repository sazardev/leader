-- Python documentation on K: the stubs give types, this gives the real docstring.
local M = {}

function M.setup()
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("leader_pyhelp", { clear = true }),
    pattern = "python",
    callback = function(args)
      vim.keymap.set("n", "K", function()
        require("utils.pyhelp").show()
      end, { buffer = args.buf, desc = "Python documentation (docstring)" })
      vim.keymap.set("n", "gK", vim.lsp.buf.hover, { buffer = args.buf, desc = "LSP hover (types)" })
    end,
  })
end

return M

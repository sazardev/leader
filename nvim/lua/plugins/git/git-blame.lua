-- Inline blame: author · date on the current line, toggled with <leader>Gb
return {
  "f-person/git-blame.nvim",
  lazy = false,
  opts = {
    enabled = require("core.settings").git.blame ~= false,
    message_template = " <author> · <date>",
    date_format = "%Y-%m-%d",
    virtual_text_column = 80,
  },
  config = function(_, opts)
    require("gitblame").setup(opts)
  end,
}

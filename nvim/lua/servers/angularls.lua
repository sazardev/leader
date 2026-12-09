-- angularls attaches to every typescript/html buffer in single-file mode when
-- no root matches; gate it to Angular projects so plain TS/JS and Electron
-- files don't pay for an ngserver that cannot serve them.
return {
  root_dir = function(bufnr, on_dir)
    local name = vim.api.nvim_buf_get_name(bufnr)
    if name == "" or name:match "^%a[%w+.-]*://" then
      return
    end
    local found = vim.fs.find({ "angular.json", "nx.json" }, { path = vim.fs.dirname(name), upward = true })[1]
    if found then
      on_dir(vim.fs.dirname(found))
    end
  end,
}

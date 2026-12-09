-- Settings panel: git (see prefs/init.lua for the item contract)
return {
  {
    group = "Git",
    label = "Line blame (author · date)",
    kind = "toggle",
    id = "git.blame",
    apply = function(on)
      if on then
        require("gitblame").enable()
      else
        require("gitblame").disable()
      end
    end,
  },
}

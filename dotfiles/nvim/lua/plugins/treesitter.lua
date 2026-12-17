
 return {
   "nvim-treesitter/nvim-treesitter",
   -- The rewrite on `main` removed nvim-treesitter.configs, which this file uses.
   branch = "master",
   build = ":TSUpdate",
   config = function()
    local config = require("nvim-treesitter.configs")
    config.setup({
      ensure_installed = {"lua", "javascript", "python"},
      highlight = { enable = true },
      indent = { enable = true }
    })
   end
}

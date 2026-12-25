vim.api.nvim_create_user_command("Flipbook", function()
  require("flipbook").open()
end, { desc = "Watch this file's git history, with the current line pinned" })

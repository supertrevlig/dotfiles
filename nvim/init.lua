-- ╭────────────────────────────────────────────────────────────────────────╮
-- │                                  VIM                                   │
-- ╰────────────────────────────────────────────────────────────────────────╯

local opt = vim.opt

opt.breakindent   = true                                    -- Indent wrapped lines
opt.clipboard     = "unnamedplus"                           -- Use system clipboard
opt.completeopt   = { "menuone", "noselect", "popup" }      -- Completion behaviour
opt.confirm       = true                                    -- Confirm instead of failing on unsaved buffers
opt.gdefault      = true                                    -- :s replaces all matches by default
opt.ignorecase    = true                                    -- Case-insensitive search
opt.laststatus    = 3                                       -- Single global statusline
opt.linebreak     = true                                    -- Wrap at word boundaries
opt.scrolloff     = 15                                      -- Keep context around cursor
opt.showcmd       = false                                   -- Don't show pending commands
opt.showmode      = false                                   -- Don't show mode in the command line
opt.signcolumn    = "yes"                                   -- Always show sign column
opt.smartcase     = true                                    -- Case-sensitive if search has uppercase
opt.splitbelow    = true                                    -- Horizontal splits below
opt.splitright    = true                                    -- Vertical splits right
opt.timeoutlen    = 300                                     -- Faster key sequence timeout
opt.undofile      = true                                    -- Persistent undo
opt.updatetime    = 250                                     -- Faster CursorHold / swap writes
opt.winborder     = "single"                                -- Border for floating windows

vim.g.maplocalleader = ","                                 -- Local mapping prefix

vim.keymap.set("i", "jk", "<esc>", { silent = true })
vim.keymap.set("n", "<BS>", "<cmd>nohlsearch<cr>", { silent = true })
vim.keymap.set("n", "<F2>", "<cmd>edit " .. vim.fn.fnameescape(vim.fn.stdpath("config") .. "/init.lua") .. "<cr>", { silent = true })

vim.keymap.set("n", "<C-h>", "<C-w>h", { silent = true })
vim.keymap.set("n", "<C-j>", "<C-w>j", { silent = true })
vim.keymap.set("n", "<C-k>", "<C-w>k", { silent = true })
vim.keymap.set("n", "<C-l>", "<C-w>l", { silent = true })

-- ╭────────────────────────────────────────────────────────────────────────╮
-- │                                PACKAGES                                │
-- ╰────────────────────────────────────────────────────────────────────────╯

vim.pack.add({
  { src = "https://github.com/catppuccin/nvim", name = "catppuccin" },
  { src = "https://github.com/HiPhish/rainbow-delimiters.nvim", name = "rainbow-delimiters" },
  { src = "https://github.com/nvim-mini/mini.pairs", name = "mini.pairs" },
  { src = "https://github.com/julienvincent/nvim-paredit", name = "nvim-paredit" },
  { src = "https://github.com/Olical/conjure", name = "conjure" },
})

require("mini.pairs").setup()
require("nvim-paredit").setup()

-- Conjure: Chez Scheme REPL
vim.g["conjure#client#scheme#stdio#command"] = "scheme"
vim.g["conjure#client#scheme#stdio#prompt_pattern"] = ">+ "
vim.g["conjure#client#scheme#stdio#value_prefix_pattern"] = false
vim.g["conjure#client#scheme#stdio#enable_completions"] = false -- use scheme_langserver LSP completion instead

require("catppuccin").setup({
  integrations = { rainbow_delimiters = true },
})

vim.cmd.colorscheme("catppuccin-nvim")

-- Scheme builtins, keywords and numbers use the normal text colour
local function scheme_highlights()
  vim.api.nvim_set_hl(0, "@function.builtin.scheme", { link = "Normal" })
  vim.api.nvim_set_hl(0, "@keyword.scheme", { link = "Normal" })
  vim.api.nvim_set_hl(0, "@number.scheme", { link = "Normal" })
end

vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("scheme_highlights", { clear = true }),
  callback = scheme_highlights,
})

scheme_highlights()

-- ╭────────────────────────────────────────────────────────────────────────╮
-- │                                  LSP                                   │
-- ╰────────────────────────────────────────────────────────────────────────╯

vim.lsp.config("lua_ls", {
  cmd = { "lua-language-server" },
  filetypes = { "lua" },
  root_markers = { ".luarc.json", ".luarc.jsonc", ".stylua.toml", "stylua.toml", ".git", "init.lua" },
  settings = {
    Lua = {
      runtime = { version = "LuaJIT" },
      diagnostics = { globals = { "vim" } },
      workspace = { checkThirdParty = false, library = { vim.env.VIMRUNTIME } },
      telemetry = { enable = false },
    },
  },
})

vim.lsp.enable("lua_ls")

local scheme_ls_dir = vim.fn.stdpath("cache") .. "/scheme-langserver"
vim.fn.mkdir(scheme_ls_dir, "p")

vim.lsp.config("scheme_langserver", {
  cmd = {
    "scheme-langserver",
    "-l", scheme_ls_dir .. "/langserver.log",
    "-f", ".scm,.ss,.sls,.sld,.sps",
  },
  filetypes = { "scheme" },
  root_dir = function(bufnr, on_dir)
    local file = vim.api.nvim_buf_get_name(bufnr)
    local root = vim.fs.root(bufnr, { "Akku.manifest", ".git" })
    on_dir(root or (file ~= "" and vim.fs.dirname(file)) or vim.uv.cwd())
  end,
})

vim.lsp.enable("scheme_langserver")

-- Built-in LSP completion (no plugin)
vim.api.nvim_create_autocmd("LspAttach", {
  callback = function(args)
    local client = vim.lsp.get_client_by_id(args.data.client_id)
    if client and client:supports_method("textDocument/completion") then
      local provider = client.server_capabilities.completionProvider
      if provider and (not provider.triggerCharacters or #provider.triggerCharacters == 0) then
        -- Server offers no trigger characters: trigger manually after a 3+ char identifier prefix.
        vim.lsp.completion.enable(true, client.id, args.buf, {
          autotrigger = false,
          -- scheme-langserver omits completion item kinds; hide Neovim's "Unknown" fallback.
          convert = function(item)
            if item.kind == nil then return { kind = "" } end
          end,
        })
        local timer = assert(vim.uv.new_timer())
        vim.api.nvim_create_autocmd({ "InsertCharPre", "InsertLeave", "BufWipeout" }, {
          buffer = args.buf,
          callback = function(ev)
            if ev.event == "BufWipeout" then
              timer:stop()
              if not timer:is_closing() then timer:close() end
            elseif ev.event == "InsertLeave" then
              timer:stop()
            else
              if vim.fn.pumvisible() ~= 0 then return end
              local col = vim.api.nvim_win_get_cursor(0)[2]
              local line = vim.api.nvim_get_current_line()
              local prefix = (line:sub(1, col) .. vim.v.char):match("[%w!$%%&*+%-%./:<=>?@%^_~]+$") or ""
              if #prefix < 3 then return end
              timer:stop()
              timer:start(25, 0, vim.schedule_wrap(function()
                if not timer:is_closing() and vim.fn.mode():sub(1, 1) == "i" and vim.fn.pumvisible() == 0 then
                  vim.lsp.completion.get()
                end
              end))
            end
          end,
        })
      else
        vim.lsp.completion.enable(true, client.id, args.buf, { autotrigger = true })
      end
    end
  end,
})

-- ╭────────────────────────────────────────────────────────────────────────╮
-- │                               TREESITTER                               │
-- ╰────────────────────────────────────────────────────────────────────────╯

-- Enable Tree-sitter highlighting wherever a parser is available
vim.api.nvim_create_autocmd("FileType", {
  callback = function(args)
    pcall(vim.treesitter.start, args.buf)
  end,
})

-- Scheme: R6RS library/program extensions
vim.filetype.add({
  extension = { sls = "scheme", sps = "scheme" },
})

-- Scheme: extra lispwords and Tree-sitter folding
vim.api.nvim_create_autocmd("FileType", {
  pattern = "scheme",
  callback = function()
    vim.opt_local.lispwords:append({
      "library", "import", "export", "case-lambda", "syntax-case",
      "with-syntax", "cond-expand", "define-property", "let*-syntax", "module",
    })
    vim.wo.foldmethod = "expr"
    vim.wo.foldexpr = "v:lua.vim.treesitter.foldexpr()"
    vim.wo.foldlevel = 99

    -- Scheme uses ' and ` as expression prefixes, not paired delimiters
    vim.api.nvim_buf_set_keymap(0, "i", "'", "'", { noremap = true })
    vim.api.nvim_buf_set_keymap(0, "i", "`", "`", { noremap = true })
  end,
})

-- ╭────────────────────────────────────────────────────────────────────────╮
-- │                                 NETRW                                  │
-- ╰────────────────────────────────────────────────────────────────────────╯

local netrw_open

vim.keymap.set("n", "-", function() netrw_open() end, { silent = true })

vim.g.netrw_banner  = 0
vim.g.netrw_keepdir = 1

-- Hide only the ./ and ../ navigation entries (hidden dotfiles stay visible)
vim.g.netrw_list_hide = [[^\.\.\?/]]

local netrw_sessions = {} -- netrw buffer number -> preview session

local function netrw_close_preview(session)
  if netrw_sessions[session.nb] == session then
    netrw_sessions[session.nb] = nil
  end
  pcall(vim.api.nvim_win_close, session.pwin, true)
  pcall(vim.api.nvim_buf_delete, session.pbuf, { force = true })
end

local function netrw_target(nb, prev)
  local candidates = { prev, vim.fn.bufnr("#") }
  vim.list_extend(candidates, vim.api.nvim_list_bufs())
  for _, b in ipairs(candidates) do
    if b and b > 0 and b ~= nb and vim.api.nvim_buf_is_valid(b) and vim.bo[b].buflisted then
      return b
    end
  end
end

local function netrw_close_session(nb)
  local session = netrw_sessions[nb]
  local prev = (session and session.prev) or vim.b[nb].netrw_prev_buf
  local nwin = (session and vim.api.nvim_win_is_valid(session.nwin)) and session.nwin or vim.fn.bufwinid(nb)
  local target = netrw_target(nb, prev)

  if session then netrw_close_preview(session) end
  if nwin ~= -1 and vim.api.nvim_win_is_valid(nwin) then
    if target then
      vim.api.nvim_win_set_buf(nwin, target)
    else
      vim.api.nvim_set_current_win(nwin)
      vim.cmd("enew")
    end
    vim.api.nvim_set_current_win(nwin)
  end
  if vim.api.nvim_buf_is_valid(nb) then
    vim.cmd("bwipeout! " .. nb)
  end
end

local function netrw_preview_update(nb)
  local session = netrw_sessions[nb]
  if not session or not vim.api.nvim_win_is_valid(session.pwin) then return end
  if vim.api.nvim_get_current_buf() ~= nb then return end

  local ok, word = pcall(vim.fn["netrw#Call"], "NetrwGetWord")
  local path
  if ok and type(word) == "string" and word ~= "" then
    path = vim.fs.normalize(vim.fs.joinpath(vim.b[nb].netrw_curdir or vim.fn.getcwd(), word))
  end

  local stat = path and vim.uv.fs_stat(path)
  local key = path and (path .. ":" .. (stat and stat.type or "")) or ""
  if key == session.key then return end
  session.key = key

  local lines, ft = {}, ""
  if stat and stat.type == "file" and stat.size <= 1024 * 1024 then
    local read_ok, content = pcall(vim.fn.readfile, path)
    if read_ok then
      lines, ft = content, vim.filetype.match({ filename = path }) or ""
    end
  end

  local buf = session.pbuf
  if not vim.api.nvim_buf_is_valid(buf) then return end
  vim.bo[buf].modifiable = true
  if not pcall(vim.api.nvim_buf_set_lines, buf, 0, -1, false, lines) then
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {})
    ft = ""
  end
  vim.bo[buf].filetype = ft
  vim.bo[buf].modified = false
  vim.bo[buf].modifiable = false
  vim.api.nvim_win_set_cursor(session.pwin, { 1, 0 })
end

netrw_open = function()
  vim.cmd("Explore " .. vim.fn.fnameescape(vim.fn.getcwd()))
  local nb = vim.api.nvim_get_current_buf()
  if vim.bo[nb].filetype ~= "netrw" or netrw_sessions[nb] then return end

  local prev = vim.b[nb].netrw_prev_buf
  if not prev or prev < 0 or prev == nb then
    prev = vim.fn.bufnr("#")
    if prev < 0 or prev == nb then prev = nil end
  end

  local nwin = vim.api.nvim_get_current_win()
  local pbuf = vim.api.nvim_create_buf(false, true)
  vim.bo[pbuf].bufhidden = "wipe"
  vim.bo[pbuf].modifiable = false
  local pwin = vim.api.nvim_open_win(pbuf, false, { split = "right" })

  local session = { nb = nb, nwin = nwin, pwin = pwin, pbuf = pbuf, key = nil, prev = prev }
  netrw_sessions[nb] = session
  vim.keymap.set("n", "<esc>", function()
    netrw_close_session(session.nb)
  end, { buffer = pbuf, silent = true })
  netrw_preview_update(nb)
end

vim.api.nvim_create_autocmd({ "CursorMoved", "TextChanged", "BufWinEnter" }, {
  group = vim.api.nvim_create_augroup("netrw_preview", { clear = true }),
  callback = function(args)
    local nb = args.buf
    if netrw_sessions[nb] then
      netrw_preview_update(nb)
    end
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  pattern = "netrw",
  group = vim.api.nvim_create_augroup("netrw", { clear = true }),
  callback = function()
    local nb = vim.api.nvim_get_current_buf()
    local prev = vim.fn.bufnr(vim.w.netrw_prvfile or "")
    if prev == -1 then prev = vim.fn.bufnr("#") end
    if prev > 0 and prev ~= nb then vim.b.netrw_prev_buf = prev end

    local opts = { silent = true, buffer = true, remap = true }
    vim.keymap.set("n", "<esc>", function()
      netrw_close_session(nb)
    end, opts)
    vim.keymap.set("n", "h",     "-",          opts)
    vim.keymap.set("n", "l",     "<cr>",       opts)
    vim.keymap.set("n", "H",     "h",          opts)
    vim.keymap.set("n", ".", function()
      vim.cmd("Explore " .. vim.fn.fnameescape(vim.fn.getcwd()))
    end, opts)
  end,
})

-- Wipe netrw once a file is opened from it and restore the pre-netrw buffer as alternate.
vim.api.nvim_create_autocmd("BufLeave", {
  callback = function(args)
    local nb = args.buf
    if vim.bo[nb].filetype ~= "netrw" then return end
    local prev = vim.b[nb].netrw_prev_buf
    vim.schedule(function()
      if not vim.api.nvim_buf_is_valid(nb) then return end
      if vim.api.nvim_get_current_buf() == nb then return end
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        if vim.api.nvim_win_get_buf(win) == nb then return end
      end
      local cur = vim.api.nvim_get_current_buf()
      local session = netrw_sessions[nb]

      -- Moving to another netrw buffer (directory navigation): keep the preview session.
      if vim.bo[cur].filetype == "netrw" then
        if session then
          netrw_sessions[nb] = nil
          session.nb = cur
          netrw_sessions[cur] = session
        end
        if prev and not vim.b[cur].netrw_prev_buf then
          vim.b[cur].netrw_prev_buf = prev
        end
        if vim.api.nvim_buf_is_valid(nb) then
          vim.cmd("bwipeout! " .. nb)
        end
        netrw_preview_update(cur)
        return
      end

      if session then netrw_close_preview(session) end
      vim.cmd("bwipeout! " .. nb)
      if prev and prev ~= cur and vim.api.nvim_buf_is_valid(prev) and vim.bo[prev].buflisted then
        vim.fn.setreg("#", prev)
      end
    end)
  end,
})

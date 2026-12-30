local M = {}

local defaults = {
  executables = { "git", "yadm", "yadme" },
  cwd = {
    yadm = { ".script/", "dotfiles/", ".bin/", ".local/", ".config/" },
    yadme = { ".config/me-yadm", ".dotwiki", ".local", ".claude-share", ".agents" },
  },
}

local config = vim.deepcopy(defaults)

local function normalize_root(path)
  path = vim.fn.expand(path)
  if vim.fn.isabsolutepath(path) == 0 then
    path = (vim.env.HOME or vim.fn.expand("~")) .. "/" .. path
  end
  return vim.fs.normalize(path)
end

local function cwd_roots(cmd)
  local roots = config.cwd[cmd] or {}
  if type(roots) == "string" then
    roots = { roots }
  end
  return roots
end

local function match_len(cwd, root)
  root = normalize_root(root)
  if cwd == root then
    return #root
  end
  local prefix = root:sub(-1) == "/" and root or root .. "/"
  if vim.startswith(cwd, prefix) then
    return #root
  end
  return -1
end

local function detect_cmd()
  local cmds = config.executables
  if type(cmds) == "string" then
    cmds = { cmds }
  end

  local cwd = vim.fs.normalize(vim.fn.getcwd())
  for _, cmd in ipairs(cmds) do
    if cmd == "git" and vim.fn.isdirectory(cwd .. "/.git") == 1 then
      return "git"
    end
  end

  local home = normalize_root("~")
  local best_cmd, best_len = nil, -1
  for _, cmd in ipairs(cmds) do
    if (cmd == "yadm" or cmd == "yadme") and vim.fn.executable(cmd) == 1 then
      if cwd == home then
        return cmd
      end
      for _, root in ipairs(cwd_roots(cmd)) do
        local len = match_len(cwd, root)
        if len > best_len then
          best_cmd, best_len = cmd, len
        end
      end
    end
  end
  return best_cmd or "git"
end

local function gv_invoke(opts)
  local visual = opts.range > 0 and 1 or 0
  vim.fn["gv#run"](opts.bang and 1 or 0, visual, opts.line1, opts.line2, opts.args)
end

local function run_with_context(cmd, opts)
  if cmd == "git" then
    gv_invoke(opts)
    return
  end

  local repo = vim.fn.systemlist({ cmd, "introspect", "repo" })[1]
  if not repo or repo == "" then
    vim.notify("GV: cannot resolve " .. cmd .. " repository", vim.log.levels.ERROR)
    return
  end

  -- GV creates a scratch log buffer, so b:git_dir alone would be lost.
  -- g:fugitive_event is fugitive's repo override and covers that buffer.
  local saved_event = vim.g.fugitive_event
  local saved_executable = vim.g.fugitive_git_executable
  vim.g.fugitive_event = repo
  vim.g.fugitive_git_executable = cmd
  local ok, err = pcall(gv_invoke, opts)
  vim.g.fugitive_event = saved_event
  vim.g.fugitive_git_executable = saved_executable

  if not ok then
    vim.notify("GV: " .. tostring(err), vim.log.levels.ERROR)
  elseif vim.bo.filetype == "GV" then
    vim.b.git_dir = repo
  end
end

function M.run(opts)
  run_with_context(detect_cmd(), opts)
end

function M.setup(opts)
  config = vim.deepcopy(defaults)
  opts = opts or {}
  if opts.executables ~= nil then
    config.executables = opts.executables
  end
  if opts.cwd ~= nil then
    for cmd, roots in pairs(opts.cwd) do
      config.cwd[cmd] = roots
    end
  end

  vim.api.nvim_create_user_command("GV", function(cmd_opts)
    M.run(cmd_opts)
  end, {
    bang = true,
    nargs = "*",
    range = true,
    complete = "customlist,fugitive#CompleteObject",
    desc = "GV using git/yadm/yadme selected by cwd",
  })
end

return M
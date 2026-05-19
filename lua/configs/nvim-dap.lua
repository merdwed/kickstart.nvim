local dap = require("dap")

local mason_path = vim.fn.stdpath("data") .. "/mason/packages/netcoredbg/netcoredbg/netcoredbg"

local netcoredbg_adapter = {
  type = "executable",
  command = mason_path,
  args = { "--interpreter=vscode" },
}
local function get_launch_profiles(csproj)
  local proj_dir = vim.fn.fnamemodify(csproj, ":h")
  local file = proj_dir .. "/Properties/launchSettings.json"

  if vim.fn.filereadable(file) == 0 then
    return {}
  end

  local json = table.concat(vim.fn.readfile(file), "\n")
  local ok, data = pcall(vim.fn.json_decode, json)

  if not ok or not data.profiles then
    return {}
  end

  return data.profiles
end
local function get_active_profile(csproj)
  local user_file = csproj .. ".user"

  if vim.fn.filereadable(user_file) == 0 then
    return nil
  end

  local lines = vim.fn.readfile(user_file)

  for _, line in ipairs(lines) do
    local profile = line:match("<ActiveDebugProfile>(.-)</ActiveDebugProfile>")
    if profile then
      return profile
    end
  end

  return nil
end

local function pick_profile(profiles, active)
  local keys = vim.tbl_keys(profiles)

  if #keys == 0 then
    print("No profiles found")
    return nil
  end

  local choices = { "Select profile:" }
  local default_index = 1

  for i, name in ipairs(keys) do
    local label = name

    if name == active then
      label = label .. " (active)"
      default_index = i
    end

    table.insert(choices, string.format("%d. %s", i, label))
  end

  local choice = vim.fn.inputlist(choices)

  if choice < 1 or choice > #keys then
    return nil
  end

  return keys[choice]
end

local function get_target_framework(csproj)
  local lines = vim.fn.readfile(csproj)

  for _, line in ipairs(lines) do
    local tf = line:match("<TargetFramework>(.-)</TargetFramework>")
    if tf then
      return tf
    end
  end

  return "net9.0" -- fallback
end
local function build_dll_path(csproj)
  local proj_dir = vim.fn.fnamemodify(csproj, ":h")
  local proj_name = vim.fn.fnamemodify(csproj, ":t:r")
  local framework = get_target_framework(csproj)

  return proj_dir
    .. "/bin/Debug/"
    .. framework
    .. "/"
    .. proj_name
    .. ".dll"
end
local function build_config(csproj, profile_name, profiles)
  local profile = profiles[profile_name]

  if not profile then
    error("Profile not found")
  end

  local dll = build_dll_path(csproj)

  return {
    type = "coreclr",
    name = profile_name,
    request = "launch",
    program = dll,
    cwd = vim.fn.fnamemodify(csproj, ":h"),
    env = profile.environmentVariables or {},
    args = profile.commandLineArgs and vim.split(profile.commandLineArgs, " ") or {},
  }
end
local function is_runnable_project(csproj)
  local proj_dir = vim.fn.fnamemodify(csproj, ":h")

  -- 1. Preferred: launchSettings.json
  local launch = proj_dir .. "/Properties/launchSettings.json"
  if vim.fn.filereadable(launch) == 1 then
    return true
  end

  -- 2. Fallback: OutputType=Exe
  local lines = vim.fn.readfile(csproj)
  for _, line in ipairs(lines) do
    if line:match("<OutputType>Exe</OutputType>") then
      return true
    end
  end

  return false
end

local function find_runnable_projects()
  local csprojs = vim.fn.glob("**/*.csproj", true, true)
  local runnable = {}

  for _, proj in ipairs(csprojs) do
    if is_runnable_project(proj) then
      table.insert(runnable, proj)
    end
  end

  return runnable
end

local function pick_project(projects)
  if #projects == 0 then
    print("No runnable projects (with launch.json) found")
    return nil
  end

  local choices = { "Select project:" }

  for i, proj in ipairs(projects) do
    table.insert(choices, string.format("%d. %s", i, proj))
  end

  local choice = vim.fn.inputlist(choices)

  if choice < 1 or choice > #projects then
    return nil
  end

  return projects[choice]
end


local function run_dotnet()
  local projects = find_runnable_projects()
  local csproj = pick_project(projects)

  if not csproj then
    error("No project selected")
  end

  local profiles = get_launch_profiles(csproj)
  local active = get_active_profile(csproj)

  local profile_name = pick_profile(profiles, active)

  if not profile_name then
    error("No profile selected")
  end

  local config = build_config(csproj, profile_name, profiles)

  require("dap").run(config)
end


local function get_dll()
  local projects = find_runnable_projects()
  local selected = pick_project(projects)

if not selected then
    error("No project selected") -- 💥 STOP DAP completely
  end

  return build_dll_path(selected)
end



dap.adapters.netcoredbg = netcoredbg_adapter -- needed for normal debugging
dap.adapters.coreclr = netcoredbg_adapter    -- needed for unit test debugging

dap.configurations.cs = {
  {
    type = "coreclr",
    name = "launch - netcoredbg",
    request = "launch",


    program = get_dll,

    -- justMyCode = false,
    -- stopAtEntry = false,
    -- -- program = function()
    -- --   -- todo: request input from ui
    -- --   return "/path/to/your.dll"
    -- -- end,
    -- env = {
    --   ASPNETCORE_ENVIRONMENT = function()
    --     -- todo: request input from ui
    --     return "Development"
    --   end,
    --   ASPNETCORE_URLS = function()
    --     -- todo: request input from ui
    --     return "http://localhost:5050"
    --   end,
    -- },
    -- cwd = function()
    --   -- todo: request input from ui
    --   return vim.fn.getcwd()
    -- end,
  },
}

local map = vim.keymap.set

local opts = { noremap = true, silent = true }

--map("n", "<F5>", "<Cmd>lua require'dap'.continue()<CR>", opts)
map("n", "<F5>", run_dotnet, opts)
map("n", "<S-F5>", "<Cmd>lua require'dap'.terminate()<CR>", opts)
map("n", "<C-S-F5>", "<Cmd>lua require'dap'.restart()<CR>", opts)
map("n", "<F6>", "<Cmd>lua require('neotest').run.run({strategy = 'dap'})<CR>", opts)
map("n", "<F9>", "<Cmd>lua require'dap'.toggle_breakpoint()<CR>", opts)
map("n", "<F10>", "<Cmd>lua require'dap'.step_over()<CR>", opts)
map("n", "<F11>", "<Cmd>lua require'dap'.step_into()<CR>", opts)
map("n", "<F8>", "<Cmd>lua require'dap'.step_out()<CR>", opts)
-- map("n", "<F12>", "<Cmd>lua require'dap'.step_out()<CR>", opts)
map("n", "<leader>dr", "<Cmd>lua require'dap'.repl.open()<CR>", opts)
map("n", "<leader>dl", "<Cmd>lua require'dap'.run_last()<CR>", opts)
map("n", "<leader>dt", "<Cmd>lua require('neotest').run.run({strategy = 'dap'})<CR>",
  { noremap = true, silent = true, desc = 'debug nearest test' })

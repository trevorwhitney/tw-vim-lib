local helpers = require("tests.agent.spec_helpers")

describe("drawer", function()
  local drawer, sidebar

  local function make_fake_tree()
    local tree = { open_calls = 0, close_calls = 0, opened = false }
    function tree.is_open()
      return tree.opened
    end
    function tree.open()
      tree.open_calls = tree.open_calls + 1
      tree.opened = true
    end
    function tree.close()
      tree.close_calls = tree.close_calls + 1
      tree.opened = false
    end
    return tree
  end

  before_each(function()
    package.loaded["tw.agent.drawer"] = nil
    package.loaded["tw.agent.sidebar"] = nil
    package.loaded["tw.agent.status"] = nil
    package.loaded["tw.log"] = {
      info = function() end, warn = function() end,
      error = function() end, debug = function() end,
    }
    helpers.reset_and_mock(false)
    sidebar = require("tw.agent.sidebar")
    sidebar.setup({})
    pcall(sidebar.close)
    drawer = require("tw.agent.drawer")
  end)

  after_each(function()
    pcall(sidebar.close)
  end)

  it("open() opens the tree and the sidebar", function()
    local tree = make_fake_tree()
    drawer.setup({ tree = tree })
    drawer.open()
    assert.equals(1, tree.open_calls)
    assert.is_true(sidebar.is_open())
  end)

  it("close() closes both the sidebar and the tree", function()
    local tree = make_fake_tree()
    drawer.setup({ tree = tree })
    drawer.open()
    drawer.close()
    assert.is_false(sidebar.is_open())
    assert.is_false(tree.is_open())
  end)

  it("toggle() opens when closed and closes when open", function()
    local tree = make_fake_tree()
    drawer.setup({ tree = tree })
    drawer.toggle()
    assert.is_true(tree.is_open())
    assert.is_true(sidebar.is_open())
    drawer.toggle()
    assert.is_false(tree.is_open())
    assert.is_false(sidebar.is_open())
  end)

  it("toggle() treats either half open as 'open' (closes both)", function()
    local tree = make_fake_tree()
    drawer.setup({ tree = tree })
    sidebar.open()
    assert.is_false(tree.is_open())
    drawer.toggle()
    assert.is_false(sidebar.is_open())
    assert.is_false(tree.is_open())
  end)

  it("open() is idempotent: a second call does not create a second sidebar", function()
    local tree = make_fake_tree()
    drawer.setup({ tree = tree })
    drawer.open()
    drawer.open()
    local buf = sidebar._state().buf
    local count = 0
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.api.nvim_win_get_buf(w) == buf then
        count = count + 1
      end
    end
    assert.equals(1, count)
  end)

  describe("tree mappings in the Herdr desktop app", function()
    local saved_app, saved_host, tree, calls, tree_mode

    before_each(function()
      saved_app = package.loaded["herdr-nvim.app"]
      saved_host = vim.env.HERDR_NVIM_HOST
      vim.env.HERDR_NVIM_HOST = "app"
      require("tw.agent").herdr_mode = true
      tree = make_fake_tree()
      drawer.setup({ tree = tree })
      calls = {}
      tree_mode = "native"
      package.loaded["herdr-nvim.app"] = {
        tree_mode = function() return tree_mode end,
        toggle = function() table.insert(calls, "Herdr toggle") end,
        reveal = function() table.insert(calls, "Herdr reveal") end,
      }
      vim.api.nvim_create_user_command("NvimTreeFindFile", function()
        table.insert(calls, "NvimTree reveal")
      end, {})
    end)

    after_each(function()
      vim.api.nvim_del_user_command("NvimTreeFindFile")
      vim.env.HERDR_NVIM_HOST = saved_host
      package.loaded["herdr-nvim.app"] = saved_app
      require("tw.agent").herdr_mode = false
    end)

    it("toggles and reveals in the native tree", function()
      drawer.toggle()
      drawer.reveal_file()
      assert.same({ "Herdr toggle", "Herdr reveal" }, calls)
      assert.is_false(tree.is_open())
      assert.is_false(sidebar.is_open())
    end)

    it("uses nvim-tree when the Herdr tree is set to nvim", function()
      tree_mode = "nvim"
      drawer.toggle()
      drawer.reveal_file()
      assert.same({ "NvimTree reveal" }, calls)
      assert.is_true(tree.is_open())
    end)

    it("uses nvim-tree when Herdr mode is off", function()
      require("tw.agent").herdr_mode = false
      drawer.toggle()
      drawer.reveal_file()
      assert.same({ "NvimTree reveal" }, calls)
      assert.is_true(tree.is_open())
    end)
  end)
end)

local M = {}

-- Track which buffers have had keymaps set to avoid duplicate registrations
local keymaps_set = {}

-- Use an on_attach function for server-specific configuration
function M.on_attach(_client, bufnr)
	-- Enable completion triggered by <c-x><c-o>
	vim.bo[bufnr].omnifunc = "v:lua.vim.lsp.omnifunc"

	-- Override diagnostic settings for helm templates
	if vim.bo[bufnr].buftype ~= "" or vim.bo[bufnr].filetype == "helm" or vim.bo[bufnr].filetype == "gotmpl" then
		vim.diagnostic.disable(bufnr)
		vim.defer_fn(function()
			vim.diagnostic.reset(nil, bufnr)
		end, 1000)
	end
end

local default_options = {
	lua_ls_root = vim.api.nvim_eval('get(s:, "lua_ls_path", "")'),
	rocks_tree_root = vim.api.nvim_eval('get(s:, "rocks_tree_root", "")'),
	use_eslint_daemon = true,
	eslintrc_path = nil, -- will default to project root detection
	go_build_tags = "",
}
local options = vim.tbl_extend("force", {}, default_options)

local function navigate(method, picker, opts)
	local target = require("tw.telescope").diffview_edit_target()
	local request = vim.lsp.buf[method]
	if not target then
		return (picker or request)(opts)
	end

	local api = vim.api
	local from = vim.fn.getpos(".")
	from[1] = api.nvim_get_current_buf()
	local source_file = api.nvim_buf_get_name(from[1])
	local tag = { tagname = vim.fn.expand("<cword>"), from = from }
	local conf = require("telescope.config").values
	opts = opts or {}
	opts.get_selection_window = target
	local function on_list(result)
		local items = vim.tbl_filter(function(item)
			if method == "references" and item.filename == source_file and item.lnum == from[2] then
				return false
			end
			for _, pattern in ipairs(conf.file_ignore_patterns or {}) do
				if item.filename:match(pattern) then
					return false
				end
			end
			return true
		end, result.items)
		if #items == 0 then
			vim.notify("No other LSP locations found", vim.log.levels.INFO)
			return
		end
		if #items == 1 then
			local item = items[1]
			local location = item.user_data
			local uri = location and (location.uri or location.targetUri)
			local buf = uri and vim.uri_to_bufnr(uri) or item.bufnr or vim.fn.bufadd(item.filename)
			local win = target()
			api.nvim_set_current_win(win)
			vim.cmd("normal! m'")
			vim.fn.settagstack(win, { items = { tag } }, "t")
			vim.bo[buf].buflisted = true
			api.nvim_win_set_buf(win, buf)
			api.nvim_win_set_cursor(win, { item.lnum, item.col - 1 })
			vim.cmd("normal! zv")
			return
		end

		require("telescope.pickers")
			.new(opts, {
				prompt_title = result.title,
				finder = require("telescope.finders").new_table({
					results = items,
					entry_maker = require("telescope.make_entry").gen_from_quickfix(opts),
				}),
				previewer = conf.qflist_previewer(opts),
				sorter = conf.generic_sorter(opts),
				push_cursor_on_edit = true,
				push_tagstack_on_edit = true,
			})
			:find()
	end
	if method == "references" then
		request(nil, { on_list = on_list })
	else
		request({ on_list = on_list })
	end
end

local function setup_lsp_keymaps()
	local group = vim.api.nvim_create_augroup("LspKeymaps", {
		clear = true,
	})

	vim.api.nvim_create_autocmd("LspAttach", {
		group = group,
		callback = function(args)
			local bufnr = args.buf
			local _client = vim.lsp.get_client_by_id(args.data.client_id)

			-- Only set keymaps once per buffer, even if multiple LSP servers attach
			if keymaps_set[bufnr] then
				return
			end
			keymaps_set[bufnr] = true

			-- Cleanup tracking when buffer is deleted
			vim.api.nvim_create_autocmd("BufDelete", {
				buffer = bufnr,
				once = true,
				callback = function()
					keymaps_set[bufnr] = nil
				end,
			})

			-- Delete default LSP keybindings that we're overriding with Telescope
			pcall(vim.keymap.del, "n", "grr", { buffer = bufnr })
			pcall(vim.keymap.del, "n", "gri", { buffer = bufnr })
			pcall(vim.keymap.del, "n", "grt", { buffer = bufnr })
			pcall(vim.keymap.del, "n", "gO", { buffer = bufnr })

			-- Setup LSP keymaps with which-key
			local wk = require("which-key")
			local telescope = require("telescope.builtin")

			wk.add({
				-- Replace nvim defaults with telescope equivalents
				{
					"grr",
					function()
						navigate("references", telescope.lsp_references, { fname_width = 0.4 })
					end,
					buffer = bufnr,
					desc = "LSP: References",
				},
				{
					"gri",
					function()
						navigate(
							"implementation",
							telescope.lsp_implementations,
							{ fname_width = 0.4, reuse_win = true }
						)
					end,
					buffer = bufnr,
					desc = "LSP: Implementation",
				},
				{
					"grt",
					function()
						navigate(
							"type_definition",
							telescope.lsp_type_definitions,
							{ fname_width = 0.4, reuse_win = true }
						)
					end,
					buffer = bufnr,
					desc = "LSP: Type Definition",
				},
				{
					"gO",
					function()
						telescope.lsp_document_symbols({ fname_width = 0.4, reuse_win = true })
					end,
					buffer = bufnr,
					desc = "LSP: Document Symbols",
				},
				{
					"gd",
					function()
						navigate("definition", telescope.lsp_definitions, { fname_width = 0.4, reuse_win = true })
					end,
					buffer = bufnr,
					desc = "LSP: Definition",
				},

				-- {
				-- 	"gr",
				-- 	function()
				-- 		-- until I get use to the new one
				-- 		vim.notify("using legacy references keybdinding. use grr instead", vim.log.levels.WARN)
				-- 		telescope.lsp_references({ fname_width = 0.4 })
				-- 	end,
				-- 	buffer = bufnr,
				-- 	desc = "LSP: References",
				-- 	nowait = true,
				-- },
				{
					"gI",
					function()
						telescope.lsp_incoming_calls({ fname_width = 0.4, reuse_win = true })
					end,
					buffer = bufnr,
					desc = "LSP: Incoming Calls",
				},
				{
					"go",
					function()
						telescope.lsp_outgoing_calls({ fname_width = 0.4, reuse_win = true })
					end,
					buffer = bufnr,
					desc = "LSP: Outgoing Calls",
				},
				{
					"gD",
					function()
						navigate("declaration")
					end,
					buffer = bufnr,
					desc = "LSP: Declaration",
				},
				{
					"gW",
					function()
						telescope.lsp_workspace_symbols({ fname_width = 0.4, reuse_win = true })
					end,
					buffer = bufnr,
					desc = "LSP: Workspace Symbols",
				},
				{ "<M-k>", vim.lsp.buf.signature_help, buffer = bufnr, desc = "LSP: Signature Help", mode = "i" },
				{ "<leader>k", vim.lsp.buf.hover, buffer = bufnr, desc = "LSP: Hover" },
				{
					"<leader>K",
					require("navigator.dochighlight").hi_symbol,
					buffer = bufnr,
					desc = "LSP: Highlight Symbol",
				},
				{
					"<leader>a",
					function()
						vim.notify("using legacy actions keybdinding. use gra instead", vim.log.levels.WARN)
						vim.lsp.buf.code_action({
							context = {
								diagnostics = vim.diagnostic.get(0, { lnum = vim.api.nvim_win_get_cursor(0)[1] - 1 }),
							},
						})
					end,
					buffer = bufnr,
					desc = "LSP: Code Action",
				},
				{
					"<leader>a",
					function()
						vim.notify("using legacy actions keybdinding. use gra instead", vim.log.levels.WARN)
						local context = {}
						context.diagnostics = vim.diagnostic.get(0, { lnum = vim.api.nvim_win_get_cursor(0)[1] - 1 })
						local buf = vim.api.nvim_get_current_buf()
						local startpos = vim.api.nvim_buf_get_mark(buf, "<")
						local endpos = vim.api.nvim_buf_get_mark(buf, ">")
						vim.lsp.buf.code_action({ context = context, range = { start = startpos, ["end"] = endpos } })
					end,
					buffer = bufnr,
					desc = "LSP: Range Code Action",
					mode = "v",
				},
				{
					"grn",
					function()
						local context = {}
						context.diagnostics = vim.diagnostic.get(0, { lnum = vim.api.nvim_win_get_cursor(0)[1] - 1 })
						local buf = vim.api.nvim_get_current_buf()
						local startpos = vim.api.nvim_buf_get_mark(buf, "<")
						local endpos = vim.api.nvim_buf_get_mark(buf, ">")
						vim.lsp.buf.code_action({ context = context, range = { start = startpos, ["end"] = endpos } })
					end,
					buffer = bufnr,
					desc = "LSP: Range Code Action",
					mode = "v",
				},
				-- replaced by nvim default grn
				{
					"<Space>rn",
					function()
						vim.notify("using legacy rename keybdinding. use grn instead", vim.log.levels.WARN)
						vim.lsp.buf.rename()
					end,
					buffer = bufnr,
					desc = "LSP: Rename",
				},
				{ "<leader>la", vim.lsp.codelens.run, buffer = bufnr, desc = "LSP: Run Code Lens" },
				{
					"<leader>lf",
					function()
						-- Servers only offer source.fixAll when a client names it in
						-- context.only; a bare code_action request never surfaces it,
						-- since source actions rewrite the whole document.
						vim.lsp.buf.code_action({
							context = { only = { "source.fixAll" }, diagnostics = {} },
							apply = true,
						})
					end,
					buffer = bufnr,
					desc = "LSP: Fix All (whole file)",
				},
			})
		end,
	})
end

-- Restart all LSP clients attached to the current buffer using native vim.lsp API.
-- This replaces navigator's reload_lsp() which depends on the now-removed LspStop/LspStart commands.
local function restart_lsp()
	local clients = vim.lsp.get_clients({ bufnr = 0 })
	for _, client in ipairs(clients) do
		vim.lsp.enable(client.name, false)
	end

	local timer = assert(vim.uv.new_timer())
	timer:start(500, 0, function()
		timer:close()
		vim.schedule(function()
			for _, client in ipairs(clients) do
				vim.lsp.enable(client.name)
			end
		end)
	end)
end

-- vim.lsp.config force-merges, so assigning on_attach replaces whatever the
-- server's own lsp/<name>.lua defined instead of chaining it. eslint's default
-- on_attach is what registers :LspEslintFixAll, so it has to keep running.
local function chain_on_attach(server)
	local base = (vim.lsp.config[server] or {}).on_attach
	if not base then
		return M.on_attach
	end
	return function(client, bufnr)
		base(client, bufnr)
		M.on_attach(client, bufnr)
	end
end

local function setup_lspconfig(opts)
	local capabilities = require("cmp_nvim_lsp").default_capabilities()

	-- servers wihtout additional customizations
	local basic_servers = {
		"dockerls",
		"eslint",
		"jsonnet_ls",
		"marksman",
		"nil_ls",
		"statix",
		"ts_ls",
		"jdtls",
		"csharp_ls",
		"helm_ls",
	}

	for _, server in ipairs(basic_servers) do
		vim.lsp.config(server, {
			on_attach = chain_on_attach(server),
			capabilities = capabilities,
		})
		vim.lsp.enable(server)
	end

	-- servers with additional customizations
	vim.lsp.config("gopls", {
		on_attach = chain_on_attach("gopls"),
		capabilities = capabilities,
		settings = {
			gopls = {
				analyses = {
					unreachable = false,
					unusedparams = true,
				},
				codelenses = {
					gc_details = true,
					generate = true,
					test = true,
					tidy = true,
				},
				buildFlags = { "-tags", opts.go_build_tags },
				completeUnimported = true,
				diagnosticsDelay = "500ms",
				gofumpt = false,
				matcher = "fuzzy",
				semanticTokens = false,
				staticcheck = true,
				symbolMatcher = "fuzzy",
				usePlaceholders = true,
			},
		},
	})
	vim.lsp.enable("gopls")

	vim.lsp.config("golangci_lint_ls", {
		on_attach = chain_on_attach("golangci_lint_ls"),
		capabilities = capabilities,
		cmd = { "golangci-lint-langserver" },
		filetypes = { "go", "gomod" },
		root_dir = vim.fs.root(0, { "go.work", "go.mod", ".git" }),
		init_options = {
			command = {
				"golangci-lint",
				"run",
				"--output.json.path=stdout",
				"--output.text.path=stderr",
				"--show-stats=false",
			},
		},
	})
	vim.lsp.enable("golangci_lint_ls")

	vim.lsp.config("lua_ls", {
		-- sumneko_root_path = opts.lua_ls_root,
		-- sumneko_binary = opts.lua_ls_root .. "/bin/lua-language-server",
		on_attach = chain_on_attach("lua_ls"),
		capabilities = capabilities,
		cmd = { opts.lua_ls_root .. "/bin/lua-language-server" },
		settings = {
			Lua = {
				-- runtime = {
				--   version = 'LuaJIT',
				--   path = vim.split(package.path, ';'),
				-- },
				diagnostics = {
					globals = { "vim" },
				},
				-- workspace = {
				--   library = vim.api.nvim_get_runtime_file("", true),
				--   checkThirdParty = false,
				-- },
				telemetry = { enable = false },
			},
		},
	})
	vim.lsp.enable("lua_ls")
end

-- Register LspStop/LspStart/LspRestart commands when nvim-lspconfig doesn't
-- (Neovim 0.12+ has a builtin :lsp command which causes lspconfig to skip registration)
local function register_lsp_commands()
	if vim.fn.exists(":LspStop") == 2 then
		return -- already registered (e.g., by lspconfig on older Neovim)
	end

	vim.api.nvim_create_user_command("LspStop", function(info)
		local client_names = info.fargs
		if #client_names == 0 then
			client_names = vim.iter(vim.lsp.get_clients({ bufnr = 0 }))
				:map(function(c)
					return c.name
				end)
				:totable()
		end
		for _, name in ipairs(client_names) do
			vim.lsp.enable(name, false)
		end
	end, { desc = "Disable and stop LSP client(s)", nargs = "?" })

	vim.api.nvim_create_user_command("LspStart", function(info)
		local servers = info.fargs
		if #servers == 0 then
			local ft = vim.bo.filetype
			for name, _ in pairs(vim.lsp.config._configs or {}) do
				local filetypes = vim.lsp.config[name].filetypes
				if filetypes and vim.tbl_contains(filetypes, ft) then
					table.insert(servers, name)
				end
			end
		end
		vim.lsp.enable(servers)
	end, { desc = "Enable and start LSP client(s)", nargs = "?" })

	vim.api.nvim_create_user_command("LspRestart", function()
		restart_lsp()
	end, { desc = "Restart LSP client(s) on current buffer", nargs = 0 })
end

function M.setup(lsp_options)
	-- vim.lsp.set_log_level was deprecated in Neovim 0.12
	if vim.lsp.log and vim.lsp.log.set_level then
		vim.lsp.log.set_level(vim.log.levels.ERROR)
	else
		vim.lsp.set_log_level(vim.log.levels.ERROR)
	end
	lsp_options = lsp_options or {}
	options = vim.tbl_extend("force", options, lsp_options)

	setup_lsp_keymaps()
	require("tw.navigator").setup(restart_lsp)
	setup_lspconfig(options)
	register_lsp_commands()
	local go = require("tw.languages.go")
	go.setup_build_tags(options.go_build_tags)
	go.setup_vim_go(options.go_build_tags)
end

return M

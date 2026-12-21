describe(":Gpp", function()
	local project, git_bin
	local original_cwd, original_path, original_launcher_path, original_shell

	require("tw.commands").setup()

	before_each(function()
		original_cwd = vim.fn.getcwd()
		original_path = vim.env.PATH
		original_launcher_path = vim.env.VRNSH_ORIGINAL_PATH
		original_shell = vim.o.shell
		vim.o.shell = "/bin/sh"

		project = vim.fn.tempname()
		git_bin = project .. "/bin"
		vim.fn.mkdir(project .. "/.git", "p")
		vim.fn.mkdir(git_bin, "p")

		local git = git_bin .. "/git"
		vim.fn.writefile({ "#!/bin/sh", [[printf '%s\n' "$*" >> git-calls]] }, git)
		vim.fn.setfperm(git, "rwx------")
		vim.cmd.cd(vim.fn.fnameescape(project))
	end)

	after_each(function()
		if vim.bo.buftype == "terminal" then
			vim.cmd("bwipeout!")
		end
		vim.cmd.cd(vim.fn.fnameescape(original_cwd))
		vim.fn.delete(project, "rf")
		vim.env.PATH = original_path
		vim.env.VRNSH_ORIGINAL_PATH = original_launcher_path
		vim.o.shell = original_shell
	end)

	local function assert_pull_and_push()
		vim.cmd.Gpp()
		assert.equals("terminal", vim.bo.buftype)
		assert.same({ 0 }, vim.fn.jobwait({ vim.b.terminal_job_id }, 5000))
		assert.same({ "pull --rebase", "push" }, vim.fn.readfile(project .. "/git-calls"))
	end

	it("inherits Neovim's PATH outside vrnsh", function()
		vim.env.PATH = git_bin
		vim.env.VRNSH_ORIGINAL_PATH = nil
		assert_pull_and_push()
	end)

	it("uses the caller's PATH inside vrnsh", function()
		vim.env.PATH = ""
		vim.env.VRNSH_ORIGINAL_PATH = git_bin
		assert_pull_and_push()
	end)
end)

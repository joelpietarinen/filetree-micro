VERSION = "1.0.1"

local micro = import("micro")
local config = import("micro/config")
local buffer = import("micro/buffer")
local shell = import("micro/shell")
local os = import("os")
local filepath = import("path/filepath")
local ioutil = import("io/ioutil")

local tree_view = nil
local line_to_path = {}
local line_to_parent = {}
local expanded = {}
local current_dir = ""
local margin = "  "

-- Helper function for disabling cursor in the tree view
local function select_line(bp)
	if bp == tree_view then
		bp:SelectLine()
	end
end

-- Returns the 0-based line index of the currently highlighted line
local function selected_y(bp)
	if bp.Cursor:HasSelection() then
		return bp.Cursor.CurSelection[1].Y
	end
	return bp.Cursor.Loc.Y
end

-- Returns a listing of everything in the current working directory
local function build_listing(dir)
	line_to_path = {}
	line_to_parent = {}
	local lines = {}

	table.insert(lines, "..")
	table.insert(line_to_path, filepath.Dir(dir))
	table.insert(line_to_parent, dir)

	local function add_dir(d, depth)
		local entries, err = ioutil.ReadDir(d)
		if err ~= nil then
			micro.InfoBar():Error("filetree: cannot read " .. d)
			return
		end

		local indent = string.rep(margin, depth + 1)

		for i = 1, #entries do
			local e = entries[i]
			if e:IsDir() then
				local full_path = filepath.Join(d, e:Name())
				table.insert(lines, indent .. "+ " .. e:Name() .. "/")
				table.insert(line_to_path, full_path)
				table.insert(line_to_parent, d)
				if expanded[full_path] then
					add_dir(full_path, depth + 1)
				end
			end
		end

		for i = 1, #entries do
			local e = entries[i]
			if not e:IsDir() then
				table.insert(lines, indent .. e:Name())
				table.insert(line_to_path, filepath.Join(d, e:Name()))
				table.insert(line_to_parent, d)
			end
		end
	end

	add_dir(dir, 0)
	return table.concat(lines, "\n")
end

-- Returns true if path is a directory
local function is_dir(path)
	local file_info, stat_error = os.Stat(path)
	if file_info ~= nil then
		return file_info:IsDir()
	else
		micro.InfoBar():Error("Error check if is dir: ", stat_error)
		return nil
	end
end

-- Rebuilds and displays the directory listing in the tree view
function render(dir)
	current_dir = dir
	local y = selected_y(tree_view)
	local text = build_listing(dir)
	tree_view.Buf.Type.Readonly = false
	tree_view.Buf.EventHandler:Remove(tree_view.Buf:Start(), tree_view.Buf:End())
	tree_view.Buf.EventHandler:Insert(buffer.Loc(0, 0), text)
	tree_view.Buf.Type.Readonly = true
	if y >= #line_to_path then
		y = #line_to_path - 1
	end
	tree_view.Cursor:GotoLoc(buffer.Loc(0, y))
	select_line(tree_view)
end

-- Open item at the selected position
function open_selected(bp)
	if bp ~= tree_view then
		bp:InsertNewline()
		return
	end

	local path = line_to_path[selected_y(bp) + 1]
	if path == nil then
		return
	end

	if is_dir(path) then
		expanded = {}
		render(path)
		return
	end

	bp:NextSplit()
	micro.CurPane():OpenCmd({path})
end

-- Opens the filetree
function open_filetree(bp)
	local cwd = os.Getwd()
	current_dir = cwd
	local text = build_listing(cwd)
	local buf = buffer.NewBuffer(text, "filetree")
	tree_view = bp:VSplitIndex(buf, false)
	tree_view.Buf:SetOptionNative("softwrap", false)
	tree_view.Buf:SetOptionNative("ruler", false)
	tree_view.Buf:SetOptionNative("scrollbar", false)
	tree_view.Buf.Type.Readonly = true
	tree_view.Buf.Type.Scratch = true
	tree_view:ResizePane(30)
	select_line(tree_view)
end

-- Closes the filetree
function close_filetree()
	if tree_view ~= nil then
		tree_view:Quit()
		tree_view = nil
	end
end

-- Opens the filetree if its closed and vice versa
function toggle_filetree(bp)
	if tree_view == nil then
		open_filetree(bp)
	else
		close_filetree()
	end
end

-- Registers the tree command when the plugin loads
function init()
	config.MakeCommand("tree", toggle_filetree, config.NoComplete)
end

-- Keeps the full line selected when moving up
function onCursorUp(bp)
	select_line(bp)
end

-- Keeps the full line selected when moving down
function onCursorDown(bp)
	select_line(bp)
end

-- Keeps the full line selected when clicking with the mouse
function onMousePress(bp)
	select_line(bp)
end

-- Collapses the selected directory or its parent on Left arrow
function preCursorLeft(bp)
	if bp == tree_view then
		local idx = selected_y(bp) + 1
		local path = line_to_path[idx]
		local parent = line_to_parent[idx]
		if idx > 1 and path ~= nil then
			if expanded[path] then
				expanded[path] = nil
				render(current_dir)
			elseif parent ~= nil and expanded[parent] then
				expanded[parent] = nil
				render(current_dir)
			end
		end
		return false
	end
end

-- Expands the selected directory on Right arrow
function preCursorRight(bp)
	if bp == tree_view then
		local idx = selected_y(bp) + 1
		local path = line_to_path[idx]
		if idx > 1 and path ~= nil and is_dir(path) and not expanded[path] then
			expanded[path] = true
			render(current_dir)
		end
		return false
	end
end

-- Opens the selected item instead of inserting a newline on Enter
function preInsertNewline(bp)
	if bp == tree_view then
		open_selected(bp)
		return false
	end
end

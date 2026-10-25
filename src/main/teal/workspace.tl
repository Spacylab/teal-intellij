-- The workspace: the project's tlconfig.lua, the open documents, and the one
-- `tl` env they are all checked against.
--
-- Env policy (ADR 0001, third amendment): the env is reused across checks
-- because building one costs tens of milliseconds. Every check leaves types
-- behind in it, and it caches every required module as it was on disk. So it
-- is rebuilt on any save (a saved file may be a module another file
-- requires) and after `rebuild_every` edits (a memory bound for long unsaved
-- sessions). A rebuild re-checks every open document.
--
-- Requests that search every file (Find Usages) check the whole workspace in
-- a second env, the scan, so the globals of files the open documents don't
-- require never leak into their diagnostics. The scan is built on demand and
-- dropped whenever any text it saw may have changed.

local tl = require("tl")
local uri = require("uri")
local lsp = require("lsp")
local requires = require("requires")

local type Token = tl.Token

local record Workspace
   -- The tlconfig.lua fields the server reads. The file is user code, so
   -- nothing guarantees these types; tl gets the values as they are.
   record Config
      source_dir: string
      build_dir: string
      include_dir: {string}
      global_env_def: string
      gen_compat: tl.GenCompat
      gen_target: tl.GenTarget
      disable_warnings: {string}
      warning_error: {string}
   end

   -- The outcome of checking one document. `result` is nil only when lexing
   -- failed (or when a file with parse errors made tl's check fail).
   record Check
      tokens: {Token}
      lex_errors: {tl.Error}
      parse_errors: {tl.Error}
      result: tl.Result
   end

   record Document
      uri: string
      path: string
      text: string
      version: integer
      check: Check
      -- The last non-empty semantic tokens, kept by semantic.tl so colors
      -- survive a check that classifies nothing.
      semantic_tokens: lsp.SemanticTokens
   end

   record Options
      rebuild_every: integer
   end

   -- The workspace's files and the open documents, checked together in an
   -- env of their own. Its documents are copies, sorted by path.
   record Scan
      env: tl.Env
      documents: {Document}
   end

   root: string
   config: Config
   rebuild_every: integer
   documents: {string:Document} -- by uri
   edits_since_rebuild: integer
   env: tl.Env
   -- Tokens of files read from disk, as of this env; false if unreadable.
   disk_tokens: {string:{Token} | boolean}
   scanned: Scan

   rebuild_env: function(self: Workspace)
end

local Workspace_mt: metatable<Workspace> = { __index = Workspace }

local SEP = package.config:sub(1, 1)

local function join(a: string, b: string): string
   if b:sub(1, 1) == "/" or b:match("^%a:[/\\]") then return b end
   return a .. SEP .. b
end

local function load_config(root: string): Workspace.Config
   local chunk = loadfile(join(root, "tlconfig.lua"))
   if not chunk then return {} end
   local ok, cfg = pcall(chunk)
   if not ok or not cfg is table then return {} end
   return cfg as Workspace.Config
end

-- tl finds required modules through `tl.path`, a package.path-style template
-- list. Project directories come first; the interpreter's own package.path
-- stays last so declaration files from installed rocks are still found.
local function module_path(root: string, cfg: Workspace.Config): string
   local dirs: {string} = {}
   for _, dir in ipairs(cfg.include_dir or {}) do dirs[#dirs + 1] = join(root, dir) end
   if cfg.source_dir then dirs[#dirs + 1] = join(root, cfg.source_dir) end
   dirs[#dirs + 1] = root

   local entries: {string} = {}
   for _, dir in ipairs(dirs) do
      entries[#entries + 1] = dir .. SEP .. "?.lua"
      entries[#entries + 1] = dir .. SEP .. "?" .. SEP .. "init.lua"
   end
   entries[#entries + 1] = package.path
   return table.concat(entries, ";")
end

function Workspace.new(root: string, opts?: Workspace.Options): Workspace
   local self = setmetatable({} as Workspace, Workspace_mt)
   self.root = root
   self.config = root and load_config(root) or {}
   self.rebuild_every = opts and opts.rebuild_every or 100
   self.documents = {}
   self.edits_since_rebuild = 0
   if root then tl.path = module_path(root, self.config) end
   self:rebuild_env()
   return self
end

local function new_env(cfg: Workspace.Config): tl.Env
   local env, err = tl.new_env({
      defaults = { gen_compat = cfg.gen_compat, gen_target = cfg.gen_target },
      predefined_modules = { cfg.global_env_def },
   })
   if not env then error("could not create tl env: " .. tostring(err), 0) end
   env.report_types = true
   -- Loads the predefined modules (global_env_def) up front, so the first
   -- real check doesn't pay for it.
   tl.check_string("", env, "bootstrap.tl")
   return env
end

function Workspace:rebuild_env()
   self.env = new_env(self.config)
   self.edits_since_rebuild = 0
   self.disk_tokens = {}
   self.scanned = nil
end

-- Lexes, parses and type-checks one document's current text against the
-- shared env, and keeps the outcome as `doc.check` for request handlers.
--
-- A file with parse errors is still type-checked: tl checks whatever it could
-- parse, so the type report stays current while the user is mid-edit. Its
-- type errors are not reported (see diagnostics.lua). Checking a partial AST
-- is not something tl promises to handle, hence the pcall.
local function check_in(env: tl.Env, doc: Workspace.Document): Workspace.Check
   local tokens, lex_errors = tl.lex(doc.text, doc.path)
   local out: Workspace.Check = { tokens = tokens, lex_errors = lex_errors or {}, parse_errors = {} }
   doc.check = out
   if #out.lex_errors > 0 then return out end

   local ast = tl.parse_program(tokens, out.parse_errors, doc.path)
   local lax = doc.path:sub(-4) == ".lua"
   local opts: tl.CheckOptions = { feat_lax = lax and "on" or "off", feat_arity = "on" }
   local ok, result = pcall(tl.check, ast, doc.path, opts, env)
   if ok then
      out.result = result as tl.Result
   elseif #out.parse_errors == 0 then
      error(result, 0)
   end
   return out
end

function Workspace:check(doc: Workspace.Document): Workspace.Check
   return check_in(self.env, doc)
end

function Workspace:type_report(): tl.TypeReport
   return self.env.reporter:get_report()
end

function Workspace:open(u: string, path: string, text: string, version: integer): Workspace.Document
   local doc: Workspace.Document = { uri = u, path = path, text = text, version = version }
   self.documents[u] = doc
   self.scanned = nil
   return doc
end

-- Records an edit. Returns true when this edit crossed the rebuild threshold
-- and the env was rebuilt, meaning every open document needs a re-check.
function Workspace:change(u: string, text: string, version: integer): boolean
   local doc = self.documents[u]
   if not doc then return false end
   doc.text, doc.version = text, version
   self.scanned = nil
   self.edits_since_rebuild = self.edits_since_rebuild + 1
   if self.edits_since_rebuild >= self.rebuild_every then
      self:rebuild_env()
      return true
   end
   return false
end

function Workspace:close(u: string)
   self.documents[u] = nil
   self.scanned = nil
end

local function exists(path: string): boolean
   local f = io.open(path, "r")
   if f then f:close() end
   return f ~= nil
end

local function read(path: string): string
   local f = io.open(path, "r")
   if not f then return nil end
   local text = f:read("*a")
   f:close()
   return text
end

function Workspace:document_at(path: string): Workspace.Document
   for _, doc in pairs(self.documents) do
      if doc.path == path then return doc end
   end
   return nil
end

-- tl reports "" for the file being checked, and the paths it found modules
-- at otherwise (absolute, since tl.path is built from absolute directories).
function Workspace:absolute(file: string, from_doc: Workspace.Document): string
   if file == nil then return nil end
   if file == "" then return from_doc.path end
   if self.root then return join(self.root, file) end
   return file
end

-- Tokens of any file: an open document's current ones, or the file as it is
-- on disk (lexed once per env, like the modules tl caches in it).
function Workspace:tokens_of(file: string, from_doc: Workspace.Document): {Token}
   local path = self:absolute(file, from_doc)
   local doc = path and self:document_at(path)
   if doc then return doc.check and doc.check.tokens end
   if not path then return nil end
   local cached = self.disk_tokens[path]
   if cached == nil then
      local text = read(path)
      cached = text and tl.lex(text, path) or false
      self.disk_tokens[path] = cached
   end
   if cached is {Token} then return cached end
   return nil
end

-- An LSP Location for a tl position, or nil if the file isn't a real one
-- (tl reports "stdlib.d.tl" for standard library declarations).
function Workspace:location(file: string, y: integer, x: integer, from_doc: Workspace.Document): lsp.Location
   if not y or not x then return nil end
   local path = self:absolute(file, from_doc)
   if not path then return nil end
   local doc = self:document_at(path)
   local target: string
   if doc then
      target = doc.uri
   elseif exists(path) then
      target = uri.from_path(path)
   else
      return nil
   end
   local pos: lsp.Position = { line = y - 1, character = x - 1 }
   return { uri = target, range = { start = pos, ["end"] = pos } }
end

-- Every .tl file under the root (.d.tl included), skipping hidden
-- directories and the config's build_dir.
function Workspace:files(): {string}
   if not self.root then return {} end
   local build = self.config.build_dir
   local skip = build is string and join(self.root, build) .. SEP
   local out: {string} = {}
   for _, path in ipairs(requires.tl_files(self.root)) do
      if not skip or path:sub(1, #skip) ~= skip then out[#out + 1] = path end
   end
   return out
end

-- The scan: open documents with their editor text, other workspace files as
-- they are on disk. A file tl can't check still contributes what it could.
function Workspace:scan(): Workspace.Scan
   if self.scanned then return self.scanned end
   local docs: {Workspace.Document} = {}
   local open: {string:boolean} = {}
   for _, d in pairs(self.documents) do
      open[d.path] = true
      docs[#docs + 1] = { uri = d.uri, path = d.path, text = d.text, version = d.version }
   end
   for _, path in ipairs(self:files()) do
      local text = not open[path] and read(path)
      if text then docs[#docs + 1] = { uri = uri.from_path(path), path = path, text = text } end
   end
   table.sort(docs, function(a: Workspace.Document, b: Workspace.Document): boolean return a.path < b.path end)

   local env = new_env(self.config)
   for _, d in ipairs(docs) do pcall(check_in, env, d) end
   self.scanned = { env = env, documents = docs }
   return self.scanned
end

return Workspace

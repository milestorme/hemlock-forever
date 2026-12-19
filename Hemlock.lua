if (select(2, UnitClass("player"))) ~= "ROGUE" then return end

--[[
Name: Hemlock Forever
Revision: $Rev: 1.0.0-forever $
WoW Forever port by Hexx, based on Hemlock for SoD
Developed by: Antiarc
Currently maintained by: Grome
Documentation:
Github: https://github.com/taxidriveer/Hemlock
Description: Minimalistic addon to automate poison buying and creation
Dependencies: Ace-3.0, LibDropdown-1.0
]]--

--[[*** WoW Forever compatibility (1.60.1, interface 16001) ***]]--
-- This client runs the modern engine: the classic tradeskill and spellbook APIs and several
-- item / merchant globals are gone. File-local stand-ins keep the rest of Hemlock unchanged
-- without creating globals that other addons might trip over.
local POISONS_PROFESSION_ID = 40 -- skill line of the Poisons profession
local POISONS_SPELL_ID = 2842    -- the "Poisons" spell

local GetItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local IsUsableSpell = (C_Spell and C_Spell.IsSpellUsable) or IsUsableSpell
local getglobal = getglobal or function(name) return _G[name] end

local GetMerchantItemInfo = GetMerchantItemInfo or function(index)
	local info = C_MerchantFrame.GetItemInfo(index)
	if not info then return nil end
	return info.name, info.texture, info.price, info.stackCount, info.numAvailable,
		info.isPurchasable, info.isUsable, info.hasExtendedCost
end

local GetCoinTextureString = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString)
	or GetCoinTextureString
	or function(copper)
		local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
		local out = ""
		if g > 0 then out = out .. g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t " end
		if g > 0 or s > 0 then out = out .. s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t " end
		return out .. c .. "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
	end

-- Poisons now lives in the unified professions window, and its recipes are only
-- available once that window is showing Poisons and has finished loading.
local function PoisonsWindowReady()
	-- Deliberately does NOT require ProfessionsFrame. That global comes from
	-- Blizzard_Professions, which is load-on-demand: before the professions UI has been
	-- opened once in a session the global is nil, and a nil check here made this function
	-- permanently false - which is exactly what left a parked vendor run polling for ten
	-- minutes and then giving up. What matters is whether poison recipes are readable, and
	-- the API says so without reference to any frame.
	local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
	if not ok or type(info) ~= "table" then return false end
	if info.professionID ~= POISONS_PROFESSION_ID then return false end
	local readyOk, ready = pcall(C_TradeSkillUI.IsTradeSkillReady)
	return (readyOk and ready) and true or false
end

-- Open the Blizzard-panel version of the options. The id has to be the NUMBER Blizzard
-- assigned the category (see the note in Options.lua); passing the addon name here is
-- what used to make this command throw. Both calls are pcall'd because a slash command
-- has no business handing the player a Lua error if this API moves again - it falls
-- through to Hemlock's own settings window, which is the better panel anyway.
local function OpenOptionsPanel()
	local panel = HemlockOptions
	local category = panel and panel.settingsCategory
	local id = category and ((category.GetID and category:GetID()) or category.ID)
	if Settings and Settings.OpenToCategory and type(id) == "number" then
		if pcall(Settings.OpenToCategory, id) then return end
	end
	if InterfaceOptionsFrame_OpenToCategory and panel then
		if pcall(InterfaceOptionsFrame_OpenToCategory, panel) then return end
	end
	if Hemlock and Hemlock.OpenConfigWindow then Hemlock:OpenConfigWindow() end
end

--[[*** Configuration ***]]--

--[[
	-- Item IDs - using these precludes the need to hardcode icon paths or localize item names.
	Crippling: 3775
	Instant: 6947
	Wound: 10918
	Mind-numbing: 5237
	Anesthetic: 21835
	Deadly: 2892

	-- I need the Deathweed to check if it's a poison vendor. Yay for locale-agnostic code!
	Deathweed: 5173

	These are the IDs of items that Hemlock should check to decide if we have an empty cache or not.
	It's not foolproof, but it should help a bit.
]]--

--[[ These should be the rank 1 poison IDs - ie, without a rank suffix! ]]--
local poisonIDs = {6947, 2892, 3775, 10918, 5237}

--[[ These are all the Wound Poison item IDs, used for alternative icon ]]--
local woundPoisonIDs = {10918,10920,10921,10922}
local cripplingPoisonIDs = {3775,3776}

--[[ Flash powder. Don't need anything else right now. ]]--
local reagentIDs = {5140}

--[[*** End Configuration ***]]--

--[[ Some poisons (e.g. Occult Poison I) carry their rank as part of the base item name.
     Strip a trailing " I"/" II"/... so rank tracking works like every other poison. ]]--
local function StripPoisonRank(name)
	if not name then return name end
	return (name:gsub("%s+[IVX]+$", ""))
end

Hemlock = LibStub("AceAddon-3.0"):NewAddon("Hemlock", "AceConsole-3.0", "AceEvent-3.0", "AceTimer-3.0")

-- Shared with VendorRun.lua, which needs the same compatibility shims rather than its own copies.
Hemlock.api = {
	GetItemCount = GetItemCount,
	GetItemInfo = GetItemInfo,
	GetMerchantItemInfo = GetMerchantItemInfo,
	GetCoinTextureString = GetCoinTextureString,
	PoisonsWindowReady = PoisonsWindowReady,
}

-- Reagents that are not an ingredient of any poison and simply have their own threshold
-- (Flash Powder). The vendor run needs the list to restock them.
Hemlock.reagentIDs = reagentIDs

local defaults = {
	profile = {
		poisonRequirements = {},
		reagentRequirements = {},
		autoBuy = {},
		dontUse = {},
		options = {}
	}
}

local confirmationCheckBox
function Hemlock:ShowBuyCheckbox(popup)
	if not confirmationCheckBox or not popup then return end
	confirmationCheckBox:SetParent(popup)
	confirmationCheckBox:ClearAllPoints()
	confirmationCheckBox:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -8.5, -8.5)
	confirmationCheckBox:SetChecked(false)
	confirmationCheckBox:Show()
end

function Hemlock:Register()
	local options = {
		type='group',
		args = {
			-- order matters here now that this tree is also shown as a window: without it
			-- AceConfigDialog lists everything alphabetically, which buries the settings
			-- among the one-off buttons.
			autobuy = {
				type = "toggle",
				order = 1,
				cmdHidden = true,
				name = self:L("option_vendorRunBuy"),
				desc = self:L("option_vendorRunBuy_desc"),
				get = function() return (Hemlock.db.profile.options.vendorRun or "off") ~= "off" end,
				set = function(_, v)
					if v then
						-- Only ever promotes "off" to "buy": ticking this must not quietly
						-- turn crafting off for someone who had "make" set.
						if (Hemlock.db.profile.options.vendorRun or "off") == "off" then
							Hemlock.db.profile.options.vendorRun = "buy"
						end
					else
						Hemlock.db.profile.options.vendorRun = "off"
					end
					Hemlock:RefreshOptions()
				end,
			},
			automake = {
				type = "toggle",
				order = 2,
				cmdHidden = true,
				name = self:L("option_vendorRunMake"),
				desc = self:L("option_vendorRunMake_desc"),
				-- Making implies buying, so ticking this turns both on. The pair cannot
				-- express "make without buy", which is the point of using two of them.
				get = function() return (Hemlock.db.profile.options.vendorRun or "off") == "make" end,
				set = function(_, v)
					Hemlock.db.profile.options.vendorRun = v and "make" or "buy"
					Hemlock:RefreshOptions()
				end,
			},
			woundIcon = {
				type = "toggle",
				order = 9,
				cmdHidden = true,
				name = self:L("option_alternativeWoundPoisonIcon"),
				desc = self:L("option_alternativeWoundPoisonIcon_desc"),
				get = function() return Hemlock.db.profile.options.alternativeWoundPoisonIcon end,
				set = function(_, v)
					Hemlock.db.profile.options.alternativeWoundPoisonIcon = v
					Hemlock:InitFrames()
					Hemlock:RefreshOptions()
				end,
			},
			crippleIcon = {
				type = "toggle",
				order = 10,
				cmdHidden = true,
				name = self:L("option_alternativeCripplingPoisonIcon"),
				desc = self:L("option_alternativeCripplingPoisonIcon_desc"),
				get = function() return Hemlock.db.profile.options.alternativeCripplingPoisonIcon end,
				set = function(_, v)
					Hemlock.db.profile.options.alternativeCripplingPoisonIcon = v
					Hemlock:InitFrames()
					Hemlock:RefreshOptions()
				end,
			},
			autorun = {
				dialogHidden = true,
				type = "select",
				order = 1,
				name = self:L("option_vendorRun"),
				desc = self:L("option_vendorRun_desc"),
				values = {
					off  = self:L("option_vendorRun_off"),
					buy  = self:L("option_vendorRun_buy"),
					make = self:L("option_vendorRun_make"),
				},
				get = function() return Hemlock.db.profile.options.vendorRun or "off" end,
				set = function(_, v)
					Hemlock.db.profile.options.vendorRun = v
					Hemlock:Print(self:L("option_vendorRun"), "-|cffffd200", self:L("option_vendorRun_" .. v) .. "|r")
					Hemlock:RefreshOptions()
				end,
			},
			goldcap = {
				type = "range",
				order = 3,
				name = self:L("option_vendorRunGoldCap"),
				desc = self:L("option_vendorRunGoldCap_desc"),
				min = 0,
				max = 500,
				step = 1,
				get = function() return (Hemlock.db.profile.options.vendorRunGoldCap or 0) / 10000 end,
				set = function(_, v) Hemlock.db.profile.options.vendorRunGoldCap = v * 10000 end,
			},
			minimap = {
				type = "toggle",
				order = 4,
				name = self:L("option_minimap"),
				desc = self:L("option_minimap_desc"),
				get = function() return not Hemlock.db.profile.options.minimapHide end,
				set = function(_, v)
					Hemlock.db.profile.options.minimapHide = not v
					Hemlock:UpdateMinimapButton()
				end,
			},
			smartPoisonCount = {
				type = "toggle",
				order = 5,
				name = self:L("option_smartPoisonCount"),
				desc = self:L("option_smartPoisonCount_desc"),
				get = function() return Hemlock.db.profile.options.smartPoisonCount end,
				set = function(_, v)
					Hemlock.db.profile.options.smartPoisonCount = v
					Hemlock:InitFrames()
					Hemlock:RefreshOptions()
				end,
			},
			chatMessages = {
				type = "toggle",
				order = 6,
				name = self:L("option_chatMessages"),
				desc = self:L("option_chatMessages_desc"),
				get = function() return Hemlock.db.profile.options.chatMessages end,
				set = function(_, v)
					Hemlock.db.profile.options.chatMessages = v
					Hemlock:RefreshOptions()
				end,
			},
			buyConfirmation = {
				type = "toggle",
				order = 7,
				name = self:L("option_buyConfirmation"),
				desc = self:L("option_buyConfirmation_desc"),
				get = function() return Hemlock.db.profile.options.buyConfirmation end,
				set = function(_, v)
					Hemlock.db.profile.options.buyConfirmation = v
					Hemlock:RefreshOptions()
				end,
			},
			ignoreLowerRankPoisons = {
				type = "toggle",
				order = 8,
				name = self:L("option_ignoreLowerRankPoisons"),
				desc = self:L("option_ignoreLowerRankPoisons_desc"),
				get = function() return Hemlock.db.profile.options.ignoreLowerRankPoisons end,
				set = function(_, v)
					Hemlock.db.profile.options.ignoreLowerRankPoisons = v
					Hemlock:InitFrames()
					Hemlock:RefreshOptions()
				end,
			},
			run = {
				type = "execute",
				order = 20,
				name = self:L("cmd_run"),
				desc = self:L("cmd_run_desc"),
				func = function() Hemlock:StartVendorRun(true) end,
			},
			craft = {
				type = "execute",
				order = 21,
				name = self:L("cmd_craft"),
				desc = self:L("cmd_craft_desc"),
				func = function() Hemlock:StartCraftOnly() end,
			},
			scan = {
				dialogHidden = true,
				type = "execute",
				order = 12,
				func = function() Hemlock:ScanPoisons(1) end,
				name = self:L("Scan_Poisons"),
				desc = self:L("Scan_Poison_Desc")
			},
			vrstatus = {
				dialogHidden = true,
				type = "execute",
				order = 13,
				name = self:L("cmd_vrstatus"),
				desc = self:L("cmd_vrstatus_desc"),
				func = function() Hemlock:VendorRunStatus() end,
			},
			ui = {
				dialogHidden = true,
				type = "execute",
				order = 14,
				name = self:L("cmd_ui"),
				desc = self:L("cmd_ui_desc"),
				func = function() Hemlock:OpenConfigWindow() end,
			},
			craftnow = {
				dialogHidden = true,
				type = "execute",
				order = 90,
				-- A diagnostic, not a feature: hidden outside -dev builds, which also takes
				-- it out of the command list and the window.
				hidden = function() return not Hemlock:IsDev() end,
				name = "Craft now (test)",
				desc = "Diagnostic: craft one poison without opening the Poisons window.",
				func = function() Hemlock:CraftNowTest() end,
			},
			reset = {
				type = "execute",
				order = 98,
				-- Only in the window: a misclick there costs every threshold, where typing
				-- /hemlock reset is already deliberate enough.
				confirm = function() return Hemlock:L("cmd_reset_desc") end,
				func = function() Hemlock:Reset() end,
				name = self:L("cmd_reset"),
				desc = self:L("cmd_reset_desc"),
			},
			options = {
				dialogHidden = true,
				type = "execute",
				order = 99,
				func = OpenOptionsPanel,
				name = self:L("cmd_options"),
				desc = self:L("cmd_options_desc"),
			},
			woundicon = {
				dialogHidden = true,
				type = "execute",
				func = function()
					if Hemlock.db.profile.options.alternativeWoundPoisonIcon == true then
						local optionName = self:L("option_alternativeWoundPoisonIcon")
						local optionState = self:L("option_StateOff")
						Hemlock.db.profile.options.alternativeWoundPoisonIcon = false
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
						self:InitFrames()
					else
						local optionName = self:L("option_alternativeWoundPoisonIcon")
						local optionState = self:L("option_StateOn")
						Hemlock.db.profile.options.alternativeWoundPoisonIcon = true
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
						self:InitFrames()
					end
					Hemlock:RefreshOptions()
				end,
				name = self:L("option_alternativeWoundPoisonIcon"),
				desc = self:L("option_alternativeWoundPoisonIcon_desc"),
			},
			cripplingicon = {
				dialogHidden = true,
				type = "execute",
				func = function()
					if Hemlock.db.profile.options.alternativeCripplingPoisonIcon == true then
						local optionName = self:L("option_alternativeCripplingPoisonIcon")
						local optionState = self:L("option_StateOff")
						Hemlock.db.profile.options.alternativeCripplingPoisonIcon = false
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
						self:InitFrames()
					else
						local optionName = self:L("option_alternativeWoundPoisonIcon")
						local optionState = self:L("option_StateOn")
						Hemlock.db.profile.options.alternativeCripplingPoisonIcon = true
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
						self:InitFrames()
					end
					Hemlock:RefreshOptions()
				end,
				name = self:L("option_alternativeCripplingPoisonIcon"),
				desc = self:L("option_alternativeCripplingPoisonIcon_desc"),
			},
			messages = {
				dialogHidden = true,
				type = "execute",
				func = function()
					if Hemlock.db.profile.options.chatMessages == true then
						local optionName = self:L("option_chatMessages")
						local optionState = self:L("option_StateOff")
						Hemlock.db.profile.options.chatMessages = false
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
					else
						local optionName = self:L("option_chatMessages")
						local optionState = self:L("option_StateOn")
						Hemlock.db.profile.options.chatMessages = true
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
					end
					Hemlock:RefreshOptions()
				end,
				name = self:L("option_chatMessages"),
				desc = self:L("option_chatMessages_desc"),
			},
			smart = {
				dialogHidden = true,
				type = "execute",
				func = function()
					if Hemlock.db.profile.options.smartPoisonCount == true then
						local optionName = self:L("option_smartPoisonCount")
						local optionState = self:L("option_StateOff")
						Hemlock.db.profile.options.smartPoisonCount = false
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
						self:InitFrames()
					else
						local optionName = self:L("option_smartPoisonCount")
						local optionState = self:L("option_StateOn")
						Hemlock.db.profile.options.smartPoisonCount = true
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
						self:InitFrames()
					end
					Hemlock:RefreshOptions()
				end,
				name = self:L("option_smartPoisonCount"),
				desc = self:L("option_smartPoisonCount_desc"),
			},
			ranks = {
				dialogHidden = true,
				type = "execute",
				func = function()
					if Hemlock.db.profile.options.ignoreLowerRankPoisons == true then
						local optionName = self:L("option_ignoreLowerRankPoisons")
						local optionState = self:L("option_StateOff")
						Hemlock.db.profile.options.ignoreLowerRankPoisons = false
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
						self:InitFrames()
					else
						local optionName = self:L("option_ignoreLowerRankPoisons")
						local optionState = self:L("option_StateOn")
						Hemlock.db.profile.options.ignoreLowerRankPoisons = true
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
						self:InitFrames()
					end
					Hemlock:RefreshOptions()
				end,
				name = self:L("option_ignoreLowerRankPoisons"),
				desc = self:L("option_ignoreLowerRankPoisons_desc"),
			},
			confirmation = {
				dialogHidden = true,
				type = "execute",
				func = function()
					if Hemlock.db.profile.options.buyConfirmation == true then
						local optionName = self:L("option_buyConfirmation")
						local optionState = self:L("option_StateOff")
						Hemlock.db.profile.options.buyConfirmation = false
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
						self:InitFrames()
					else
						local optionName = self:L("option_buyConfirmation")
						local optionState = self:L("option_StateOn")
						Hemlock.db.profile.options.buyConfirmation = true
						Hemlock:Print(optionName,"-|cffffd200",optionState.."|r")
						self:InitFrames()
					end
					Hemlock:RefreshOptions()
				end,
				name = self:L("option_buyConfirmation"),
				desc = self:L("option_buyConfirmation_desc"),
			}
		}
	}
	for k, v in pairs(self.db.profile.poisonRequirements) do
		options.args[gsub(k, " ", "")] = {
			type = "group",
			name = k,
			desc = self:L("cmd_poison_description"),
			args = {
				amount = {
					type = 'range',
					name = k,
					min = 0,
					max = 100,
					step = 5,
					isPercent = false,
					desc = self:L("specify_make", k),
					get = function()
						return self.db.profile.poisonRequirements[k]
					end,
					set = function(_,v2)
						self.db.profile.poisonRequirements[k] = v2
						self:InitFrames()
					end
				},
				exclude = {
					type = "toggle",
					name = self:L("dont_include", k),
					desc = self:L("dont_include_desc", k),
					get = function()
						return self.db.profile.dontUse[k]
					end,
					set = function(_,v2)
						self.db.profile.dontUse[k] = v2
						self:InitFrames()
					end
				}
			}
		}
	end
	for k, v in pairs(self.db.profile.reagentRequirements) do
		options.args[gsub(k, " ", "")] = {
			type = "group",
			name = k,
			desc = self:L("cmd_reagent_description"),
			args = {
				amount = {
					type = 'range',
					name = k,
					min = 0,
					max = 100,
					step = 5,
					isPercent = false,
					desc = self:L("specify_make", k),
					get = function()
						return self.db.profile.reagentRequirements[k]
					end,
					set = function(_,v2)
						self.db.profile.reagentRequirements[k] = v2
						self:InitFrames()
					end
				},
				exclude = {
					type = "toggle",
					name = self:L("dont_include", k),
					desc = self:L("dont_include_desc", k),
					get = function()
						return self.db.profile.dontUse[k]
					end,
					set = function(_,v2)
						self.db.profile.dontUse[k] = v2
						self:InitFrames()
					end
				},
				autobuy = {
					type = "toggle",
					name = self:L("autobuy", k),
					desc = self:L("autobuy_desc", k),
					get = function() return self.db.profile.autoBuy[k] end,
					set	= function(_,v) self.db.profile.autoBuy[k] = v end
				}
			}
		}
	end
	local commands
	if not self.registeredOptions then commands = {"Hemlock"} end
	LibStub("AceConfig-3.0"):RegisterOptionsTable("Hemlock", options, commands)
	if self.registeredOptions then
		LibStub("AceConfigRegistry-3.0"):NotifyChange("Hemlock")
	end
	self.registeredOptions = true
end

function Hemlock:InitializeDB()
	local function seed(id, field)
		Item:CreateFromItemID(id):ContinueOnItemLoad(function()
			local name = StripPoisonRank(GetItemInfo(id))
			if not name then return end
			self.displayCounts = nil
			local profile = self.db.profile
			defaults.profile[field][name] = 0
			if field == "reagentRequirements" then profile.poisonRequirements[name] = nil end
			if profile[field][name] == nil then profile[field][name] = 0 end
			if self.registeredOptions and not self.optionsQueued then
				self.optionsQueued = true
				C_Timer.After(0, function()
					self.optionsQueued = nil
					self:Register()
				end)
			end
		end)
	end
	for _, id in ipairs(poisonIDs) do seed(id, "poisonRequirements") end
	for _, id in ipairs(reagentIDs) do seed(id, "reagentRequirements") end
	self.db.defaults.profile.options.smartPoisonCount = false
	-- self.db.defaults, not the local `defaults` table: AceDB has already copied that
	-- one, so writing to it left chatMessages nil and silenced every PrintMessage.
	self.db.defaults.profile.options.chatMessages = true
	self.db.defaults.profile.options.buyConfirmation = true
	self.db.defaults.profile.options.alternativeWoundPoisonIcon = false
	self.db.defaults.profile.options.alternativeCripplingPoisonIcon = false
	-- On by default: a stack of Instant Poison I from levelling shouldn't stop Hemlock
	-- making Instant Poison II. Turn it off to count every rank towards your threshold.
	self.db.defaults.profile.options.ignoreLowerRankPoisons = true
	-- The vendor run: "off", "buy" (reagents only) or "make" (buy, then craft). Off by
	-- default, so updating the addon never starts spending gold on its own.
	self.db.defaults.profile.options.vendorRun = "off"
	-- Spend silently up to this much in one run and ask above it, in copper. 0 never asks.
	self.db.defaults.profile.options.vendorRunGoldCap = 100000
	-- The minimap button: shown, parked lower left where few addons put anything. The
	-- angle is in degrees around the minimap's centre and is whatever you drag it to.
	self.db.defaults.profile.options.minimapHide = false
	self.db.defaults.profile.options.minimapAngle = 198
end

function Hemlock:OnInitialize()
	self.db = LibStub("AceDB-3.0"):New("HemlockDB", defaults, true)
	self.db = LibStub("AceDB-3.0"):New("HemlockDBPC", defaults, true)
	self:InitializeDB()
	self.db:RegisterDefaults(defaults)
	self:Register()
	if pcall(self.ConfirmationPopupCheckbox, self) and confirmationCheckBoxFrame then
		confirmationCheckBoxFrame:Hide()
	end
	self.enabled = false
	self:RegisterEvent("MERCHANT_SHOW");
	self:RegisterEvent("MERCHANT_UPDATE");
	self:RegisterEvent("MERCHANT_CLOSED");
	self:RegisterEvent("BAG_UPDATE");
	self:RegisterEvent("PLAYER_LOGIN");
	-- Poisons can be learned mid-session, and PLAYER_LOGIN has already run by then. Without
	-- this the addon stays inert until a reload - which is exactly what a rogue hits the first
	-- time they train Poisons at 20.
	self:RegisterEvent("SPELLS_CHANGED");
	self.frameIndex = 0
	self.frames = {}
end

-- Fires whenever the spellbook changes, so it is the hook for learning Poisons mid-session.
-- Detection is only retried until it succeeds once; after that this does nothing, which
-- matters because SPELLS_CHANGED fires often.
function Hemlock:SPELLS_CHANGED()
	self.rankIndex = nil
	if self.poisonSpellName then return end
	self:PLAYER_LOGIN()
end

function Hemlock:PLAYER_LOGIN()
	-- Before the class check below: a rogue who has not learned Poisons yet still wants the
	-- button, and the file does not load at all for anyone who is not a rogue.
	pcall(self.UpdateMinimapButton, self)
	-- Detect whether or not we know poison. Profession spells are no longer listed in the
	-- spellbook tabs on this client, so ask about the Poisons spell directly.
	local known = IsPlayerSpell and IsPlayerSpell(POISONS_SPELL_ID)
	local professionName
	if C_TradeSkillUI.GetProfessionInfoBySkillLineID then
		local ok, info = pcall(C_TradeSkillUI.GetProfessionInfoBySkillLineID, POISONS_PROFESSION_ID)
		if ok and type(info) == "table" then
			professionName = info.professionName
			known = known or (info.skillLevel or 0) > 0
		end
	end
	if not known then return end
	self.poisonSpellName = C_Spell.GetSpellName(POISONS_SPELL_ID) or professionName
	if not self.poisonSpellName then return end
	-- Backward compatibility
	if Hemlock.db.profile.options.smartButtonCount == true then
		Hemlock.db.profile.options.smartPoisonCount = true
		Hemlock.db.profile.options.smartButtonCount = nil
	end
end

-- LibDropdown recycles root frames. Check the menu data before closing one.
local activeMenu, activeData, activeOwner
function Hemlock:CloseButtonMenu(vendorOnly)
	if activeMenu and activeMenu.data == activeData and activeMenu:IsShown()
		and (not vendorOnly or activeOwner ~= "minimap") then
		activeMenu:Hide()
		activeMenu, activeData, activeOwner = nil, nil, nil
		return true
	end
end

function Hemlock:OpenButtonMenu(data, button, minimap)
	local owner = minimap and "minimap" or button
	local same = activeOwner == owner
	if self:CloseButtonMenu() and same then return end
	local menu = LibStub("LibDropdown-1.0"):OpenAce3Menu(data)
	activeMenu, activeData, activeOwner = menu, data, owner
	-- Snapshot the button position without connecting its anchor family to the menu.
	local scale = button:GetEffectiveScale() / menu:GetEffectiveScale()
	local x, y
	if minimap then
		x, y = button:GetLeft(), button:GetBottom()
	else
		x, y = button:GetRight(), button:GetTop()
	end
	if not x or not y then return end
	menu:ClearAllPoints()
	menu:SetClampedToScreen(true)
	menu:SetPoint(minimap and "TOPRIGHT" or "TOPLEFT", UIParent, "BOTTOMLEFT",
		x * scale + (minimap and 0 or 3), y * scale + (minimap and 0 or 1))
end

function Hemlock:MakeFrame(itemID, space, lastFrame, frameType)
	local woundPoison = false
	local cripplingPoison = false
	local alternativeIconApplied = false
	local alternativeWoundPoisonIcon = Hemlock.db.profile.options.alternativeWoundPoisonIcon
	local alternativeCripplingPoisonIcon = Hemlock.db.profile.options.alternativeCripplingPoisonIcon
	local itemName, _, _, _, _, _, _, _, _, invTexture = GetItemInfo(itemID)
	itemName = StripPoisonRank(itemName) -- "Occult Poison I" -> "Occult Poison"
	-- Get wound poison ID based on the rank
	for k,v in ipairs(woundPoisonIDs) do
		if itemID == v then
			woundPoison = true
		end
	end
	-- Get crippling poison ID based on the rank
	for k,v in ipairs(cripplingPoisonIDs) do
		-- print("itemID",itemID, "v",v)
		if itemID == v then
			cripplingPoison = true
		end
	end
	-- Configure requirements to 0 if no entry in the db, used for the first load
	if not itemName then return nil end
	local targets = frameType == 1 and self.db.profile.poisonRequirements or self.db.profile.reagentRequirements
	if targets[itemName] == nil then targets[itemName] = 0 end
	-- Created frame
	local f = getglobal("HemlockPoisonButton" .. itemID)
	if not f then
		f = CreateFrame("Button", "HemlockPoisonButton" .. itemID, HemlockFrame, "HemlockPoisonTemplate")
		tinsert(self.frames, f)
	end
	f:ClearAllPoints()
	if self.frameIndex == 0 then
		f:SetPoint("TOP", HemlockFrame, "TOP", 0, space)
	else
		f:SetPoint("TOP", lastFrame, "BOTTOM", 0, space)
	end
	-- Apply alternative poisons icon
	-- WoundPoison
	if (alternativeWoundPoisonIcon and woundPoison) then
		f:SetNormalTexture(134197)
		alternativeIconApplied = true
	else
		if not alternativeIconApplied then
			f:SetNormalTexture(invTexture)
		end
	end
	-- CripplingPoison
	if (alternativeCripplingPoisonIcon and cripplingPoison) then
		f:SetNormalTexture(134799)
		alternativeIconApplied = true
	else
		if not alternativeIconApplied then
			f:SetNormalTexture(invTexture)
		end
	end
	f:Show()
	f.tooltipText = itemName
	-- Ace3 menu
	local menu = {}
	if frameType == 1 then
		menu = {
			type = "group",
			args = {
				slider = {
					type = 'range',
					name = "|cffffffff" .. itemName,
					desc = "|cffffd200" .. self:L("specify_make", itemName),
					min = 0,
					max = 100,
					step = 5,
					order = 200,
					isPercent = false,
					get = function()
						return self.db.profile.poisonRequirements[itemName]
					end,
					set = function(_,v2)
						self.db.profile.poisonRequirements[itemName] = v2
						Hemlock:ButtonText(f,itemName,frameType)
					end,
				},
				exclude = {
					type = "toggle",
					name = "|cffffffff" .. self:L("dont_include", itemName),
					desc = "|cffffd200" .. self:L("dont_include_desc", itemName),
					get = function()
						return self.db.profile.dontUse[itemName]
					end,
					set = function(_,v2)
						self.db.profile.dontUse[itemName] = v2
						local commandItemName = itemName:gsub("%s+", "")
						local buttonStatus = self.db.profile.dontUse[itemName]
						if (buttonStatus) then
							Hemlock:PrintMessage(self:L("exclude_message", commandItemName))
						end
						self:InitFrames()
					end
				},
			}
		}
		Hemlock:ButtonText(f,itemName,frameType)

		f:RegisterForClicks("LeftButtonUp", "RightButtonUp");
		f:SetScript("OnEnter", function()
				Hemlock:CloseButtonMenu(true)
				GameTooltip:Hide();
				GameTooltip:SetOwner(UIParent,"ANCHOR_NONE");
				GameTooltip:SetPoint("LEFT", "HemlockPoisonButton" .. itemID, "RIGHT",3, 0);
				GameTooltip:SetText(f.tooltipText, 1, 1, 1);
				-- which rank this will actually make: the buy window doesn't say, and the
				-- recipes are unreadable unless the Poisons window happens to be open
				local rankName = self:GetCachedRank(itemName)
				if rankName and rankName ~= itemName then
					GameTooltip:AddLine(self:L("makesrank", rankName), 0.6, 0.85, 1);
				end
				GameTooltip:AddLine (self:L("clicktobuy"));
				if Hemlock.db.profile.options.smartPoisonCount then
					GameTooltip:AddLine (self:L("clicktosetsmart",itemName,self.db.profile.poisonRequirements[itemName],self:GetPoisonsInInventory(itemName, true)));
				else
					GameTooltip:AddLine (self:L("clicktoset",itemName));
				end
				GameTooltip:Show()
		end)
		f:SetScript("OnClick", function(self, button)
			if (button == "LeftButton") then
				if Hemlock.vendorRun then Hemlock:Print(Hemlock:L("vr_inprogress")); return end
				local wanted = Hemlock.db.profile.poisonRequirements[itemName] or 0
				local have = Hemlock:GetPoisonsInInventory(itemName)
				if wanted <= have and (wanted == 0 or not Hemlock.db.profile.options.ignoreLowerRankPoisons or PoisonsWindowReady()) then
					-- already stocked: no need to open the Poisons window at all
					Hemlock:PrintMessage(Hemlock:L("skipping", itemName, wanted, have))
					PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
				else
					local visit = Hemlock.visit
					local immediate = PoisonsWindowReady()
					local request = {}
					Hemlock.manualRequest = request
					Hemlock:WithPoisonsWindow(function()
						if Hemlock.manualRequest ~= request or not Hemlock.enabled or (Hemlock.visit and Hemlock.visit ~= visit) then return end
						Hemlock.manualRequest = nil
						Hemlock:GetNeededPoisons(itemName, f, immediate)
					end)
				end
			end
			if (button == "RightButton") then
				GameTooltip:Hide();
				Hemlock:OpenButtonMenu(menu, f)
			end
		end)
	else
		menu = {
			type = "group",
			args = {
				slider = {
					type = 'range',
					name = "|cffffffff" .. itemName,
					desc = "|cffffd200" .. self:L("specify_make", itemName),
					min = 0,
					max = 100,
					step = 5,
					isPercent = false,
					order = 200,
					get = function()
						return self.db.profile.reagentRequirements[itemName]
					end,
					set = function(_,v2)
						self.db.profile.reagentRequirements[itemName] = v2
						Hemlock:ButtonText(f,itemName,frameType)
					end
				},
				autobuy = {
					type = "toggle",
					name = "|cffffffff" .. self:L("autobuy"),
					desc = "|cffffd200" .. self:L("autobuy_desc", itemName),
					get  = function() return self.db.profile.autoBuy[itemName] end,
					set	= function(_,v) self.db.profile.autoBuy[itemName] = v end
				},
				exclude = {
					type = "toggle",
					name = "|cffffffff" .. self:L("dont_include", itemName),
					desc = "|cffffd200" .. self:L("dont_include_desc", itemName),
					get = function()
						return self.db.profile.dontUse[itemName]
					end,
					set = function(_,v2)
						self.db.profile.dontUse[itemName] = v2
						local commandItemName = itemName:gsub("%s+", "")
						local buttonStatus = self.db.profile.dontUse[itemName]
						if (buttonStatus) then
							Hemlock:PrintMessage(self:L("exclude_message", commandItemName))
						end
						self:InitFrames()
					end
				}
			}
		}
		Hemlock:ButtonText(f,itemName,frameType)
		f:RegisterForClicks("LeftButtonUp", "RightButtonUp");
		f:SetScript("OnEnter", function()
				Hemlock:CloseButtonMenu(true)
				GameTooltip:Hide();
				GameTooltip:SetOwner(UIParent,"ANCHOR_NONE");
				GameTooltip:SetPoint("LEFT", "HemlockPoisonButton" .. itemID, "RIGHT", 3, 0);
				GameTooltip:SetText(f.tooltipText, 1, 1, 1);
				GameTooltip:AddLine (self:L("clicktobuy"));
				if Hemlock.db.profile.options.smartPoisonCount then
					GameTooltip:AddLine (self:L("clicktosetsmart",itemName,self.db.profile.reagentRequirements[itemName],GetItemCount(itemName)));
				else
					GameTooltip:AddLine (self:L("clicktoset",itemName));
				end
				GameTooltip:Show()
		end)
		f:SetScript("OnClick", function(self, button)
			if (button == "LeftButton") then
				local target = Hemlock.db.profile.reagentRequirements[itemName] or 0
				local toBuy = target - GetItemCount(itemID)
				if toBuy > 0 then
					Hemlock:OrderItems({[itemID] = target}, nil, f)
				else
					Hemlock:PrintMessage(Hemlock:L("skippingReagent", itemName, Hemlock.db.profile.reagentRequirements[itemName], GetItemCount(itemName)))
					PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON);
				end
			end
			if (button == "RightButton") then
				GameTooltip:Hide();
				Hemlock:OpenButtonMenu(menu, f)
			end
		end)
	end
	f.item_id = itemID
	f.item_type = frameType
	if self.db.profile.dontUse[itemName] then
		f:Hide()
		return nil
	end
	self.frameIndex = self.frameIndex + 1
	return f
end

function Hemlock:InitFrames()
	local lastFrame = nil
	local space = -3
	self.frameIndex = 0
	for k,v in pairs(poisonIDs) do
		local lf = Hemlock:MakeFrame(v, space, lastFrame, 1)
		if lf then lastFrame = lf end
	end
	for k,v in pairs(reagentIDs) do
		local lf = Hemlock:MakeFrame(v, space, lastFrame, 2)
		if lf then lastFrame = lf end
	end
	if lastFrame then
		HemlockFrame:SetHeight((lastFrame:GetHeight() + math.abs(space)) * self.frameIndex + math.abs(space))
	else
		HemlockFrame:Hide()
	end
end

-- /hemdebug <poison name>: everything Hemlock decides with, for one poison.
function Hemlock:DebugPoison(input)
	local name = (input and input ~= "") and input or "Crippling Poison"
	local function out(...) print("|cff55ff55Hemlock debug:|r", ...) end
	out("poison=[" .. name .. "] wanted=" .. tostring(self.db.profile.poisonRequirements[name])
		.. " have=" .. tostring(self:GetPoisonsInInventory(name))
		.. " spell=" .. tostring(self.poisonSpellName) .. " enabled=" .. tostring(self.enabled))
	local keys = {}
	for k, v in pairs(self.db.profile.poisonRequirements) do keys[#keys + 1] = k .. "=" .. tostring(v) end
	out("stored amounts: " .. table.concat(keys, ", "))
	out("poisons window ready=" .. tostring(PoisonsWindowReady()))
	local cached = self.GetCachedRecipe and self:GetCachedRecipe(name)
	if cached then
		local bits = {}
		for _, r in ipairs(cached.reagents or {}) do
			bits[#bits + 1] = r.count .. "x " .. tostring(r.name) .. " (" .. tostring(r.id) .. ")"
		end
		out("remembered recipe: id=" .. tostring(cached.id) .. " makes=" .. tostring(cached.makes)
			.. " reagents=" .. table.concat(bits, ", "))
	else
		out("remembered recipe: NONE - the vendor run cannot plan this poison")
	end
	if not PoisonsWindowReady() then
		out("open the Poisons window and run this again for recipe details")
		return
	end
	local recipeName, recipeID = self:GetMaxPoisonRank(name)
	out("recipe=" .. tostring(recipeName) .. " id=" .. tostring(recipeID))
	if not recipeID then return end
	local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
	if not ok or type(schematic) ~= "table" then out("recipe data unavailable"); return end
	out("makes " .. tostring(schematic.quantityMin) .. "-" .. tostring(schematic.quantityMax)
		.. ", reagent slots=" .. tostring(schematic.reagentSlotSchematics and #schematic.reagentSlotSchematics))
	for i, slot in ipairs(schematic.reagentSlotSchematics or {}) do
		local r = slot.reagents and slot.reagents[1]
		local id = r and r.itemID
		out(("  slot %d: itemID=%s name=%s needs=%s have=%s required=%s type=%s"):format(i,
			tostring(id), tostring(id and GetItemInfo(id)), tostring(slot.quantityRequired),
			tostring(id and GetItemCount(id)), tostring(slot.required), tostring(slot.reagentType)))
	end
end

function Hemlock:OnEnable()
	self:RegisterChatCommand("hemdebug", "DebugPoison")
	self.enabled = true
end

function Hemlock:OnDisable()
	self.enabled = false
	self.manualRequest = nil
	local run = self.vendorRun
	self.vendorRun = nil
	if run then
		if run.button then
			run.button:Enable()
			run.button:GetNormalTexture():SetDesaturated(false)
		end
		for _, key in ipairs({"windowTimer", "craftGuard", "drainTimer"}) do
			if run[key] then self:CancelTimer(run[key], true) end
		end
		for _, key in ipairs({"VENDORRUN", "STARTCRAFT", "CRAFT", "OPENPOISONS"}) do
			StaticPopup_Hide("HEMLOCK_" .. key)
		end
	end
	self.visit = nil
	HemlockFrame:Hide()
end

function Hemlock:Reset()
	self.db.profile.dontUse = {}
	self:InitFrames()
	self:Print(self:L("cmd_reset_message"))
end

function Hemlock:PrintMessage(text,arg)
	if (Hemlock.db.profile.options.chatMessages) then
		if arg then
			Hemlock:Print(text, arg)
		else
			Hemlock:Print(text)
		end
	end
end

function Hemlock:ButtonText(f,itemName,frameType)
	local color, poisonSmartText, reagentSmartText
	if frameType == 1 then
		-- Color the text based on inventory and requirements
		local poisonRequirement = self.db.profile.poisonRequirements[itemName] or 0
		local poisonInventory = self:GetPoisonsInInventory(itemName, true)
		if (poisonRequirement > poisonInventory) then
			color = "|cffff0055"
		else
			color = "|cff00C621"
		end
		-- Set text to Smart Poison count or default layout
		if (Hemlock.db.profile.options.smartPoisonCount and poisonRequirement and poisonInventory) then
			poisonSmartText = poisonRequirement - poisonInventory
			if poisonSmartText < 1 then
				poisonSmartText = 0
			end
			f:SetText(color .. poisonSmartText)
		else
			f:SetText(poisonRequirement .. "\n" .. color .. poisonInventory)
		end
	else
		local reagentRequirements = self.db.profile.reagentRequirements[itemName] or 0
		local reagentInventory = GetItemCount(itemName) or 0
		if (reagentRequirements > reagentInventory) then
			color = "|cffff0055"
		else
			color = "|cff00C621"
		end
		if (Hemlock.db.profile.options.smartPoisonCount and reagentRequirements and reagentInventory) then
			reagentSmartText = reagentRequirements - reagentInventory
			if reagentSmartText < 1 then
				reagentSmartText = 0
			end
			f:SetText(color .. reagentSmartText)
		else
			f:SetText(reagentRequirements .. "\n" .. color .. reagentInventory)
		end
	end
end

function Hemlock:ConfirmationPopupCheckbox()
	confirmationCheckBox = CreateFrame("CheckButton", "confirmationCheckBoxFrame", UIParent, "ChatConfigCheckButtonTemplate");
	confirmationCheckBox:SetPoint("TOPRIGHT", -8.5, -8.5);
	confirmationCheckBoxFrame:SetScale(0.92);
	confirmationCheckBoxFrameText:SetText(self:L("popup_checkBoxText"));
	confirmationCheckBoxFrameText:SetFont("Fonts\\FRIZQT__.TTF", 9.5)
	confirmationCheckBoxFrameText:SetPoint("LEFT", -23, 0);
	confirmationCheckBox.tooltip = self:L("popup_checkBox");
	confirmationCheckBox:SetScript("OnClick", function(self)
		local value = self:GetChecked()
		if value then value = false else value = true end
		Hemlock.db.profile.options.buyConfirmation = value
		Hemlock:RefreshOptions()
		PlaySound(856)
	end);
end

function Hemlock:RefreshOptions(silent)
	if not silent then PlaySound(856) end
	-- Verify if the options are loaded and update them
	if HemlockCheckBoxSmartPoisonCount then
		HemlockCheckBoxSmartPoisonCount:SetChecked(Hemlock.db.profile.options.smartPoisonCount)
		HemlockCheckBoxChatMessages:SetChecked(Hemlock.db.profile.options.chatMessages)
		HemlockCheckBoxAlternativeWoundPoisonIcon:SetChecked(Hemlock.db.profile.options.alternativeWoundPoisonIcon)
		HemlockCheckBoxAlternativeCripplingPoisonIcon:SetChecked(Hemlock.db.profile.options.alternativeCripplingPoisonIcon)
		HemlockCheckBoxBuyConfirmation:SetChecked(Hemlock.db.profile.options.buyConfirmation)
		HemlockCheckBoxIgnoreLowerRankPoisons:SetChecked(Hemlock.db.profile.options.ignoreLowerRankPoisons)
	end
	if HemlockCheckBoxVendorRunBuy then
		local mode = Hemlock.db.profile.options.vendorRun or "off"
		HemlockCheckBoxVendorRunBuy:SetChecked(mode ~= "off")
		HemlockCheckBoxVendorRunMake:SetChecked(mode == "make")
	end
end

-- A merchant can open before its stock, links or button textures are cached.
-- Keep each retry tied to this visit, including the delayed automatic purchase.
local function scanVendor(self, visit)
	if self.visit ~= visit or visit.done or not self.enabled then return end
	if not MerchantFrame or not MerchantFrame:IsVisible() then return end
	if not self.poisonSpellName then self:PLAYER_LOGIN() end
	if not self.poisonSpellName then return end
	local n = GetMerchantNumItems() or 0
	local ready = n > 0
	local auto = false
	for i = 1, n do
		local id = GetMerchantItemID(i)
		if not id or id == 0 then
			id = tonumber((GetMerchantItemLink(i) or ""):match("item:(%d+)"))
		end
		if id == 5173 then visit.poison = true end
		local name, _, price = GetMerchantItemInfo(i)
		if not id or not name or not price then ready = false end
		if name and self.db.profile.autoBuy[name] and (self.db.profile.reagentRequirements[name] or 0) > 0 then
			auto = true
			if id and not GetItemInfo(id) then ready = false end
		end
	end

	if visit.poison and not visit.buttons then
		local loaded = 0
		for _, ids in ipairs({poisonIDs, reagentIDs}) do
			for _, id in ipairs(ids) do
				if GetItemInfo(id) then
					loaded = loaded + 1
				elseif not visit.waiting[id] then
					visit.waiting[id] = true
					Item:CreateFromItemID(id):ContinueOnItemLoad(function()
						if self.visit == visit then self:MERCHANT_UPDATE() end
					end)
				end
			end
		end
		if loaded > (visit.loaded or 0) then
			visit.loaded = loaded
			self:InitFrames()
			if self.frameIndex > 0 then
				HemlockFrame:Show()
			end
		end
		visit.buttons = loaded == #poisonIDs + #reagentIDs
	end

	if not ready then return end
	if visit.poison and not visit.buttons then return end
	-- Completed ordinary stock needs no polling. A fresh merchant event can still add stock.
	visit.settled = true
	local full = visit.poison and (self.db.profile.options.vendorRun or "off") ~= "off"
	if not full and not auto then return end
	visit.done = true
	C_Timer.After(0.5, function()
		if self.visit == visit and self.enabled and MerchantFrame:IsVisible() and not visit.started then
			local active = visit.poison and (self.db.profile.options.vendorRun or "off") ~= "off"
			if active or auto then self:StartVendorRun(false, not active) end
		end
	end)
end

function Hemlock:MERCHANT_UPDATE()
	local visit = self.visit
	if not visit or visit.done or visit.pending then return end
	visit.pending = true
	C_Timer.After(0.05, function()
		visit.pending = false
		scanVendor(self, visit)
	end)
end

function Hemlock:MERCHANT_SHOW()
	if self.visit then self:MERCHANT_UPDATE(); return end
	HemlockFrame:Hide()
	if not self.enabled or select(2, UnitClass("player")) ~= "ROGUE" then return end
	self.manualRequest = nil
	local visit = { waiting = {} }
	self.visit = visit
	local delays = {0.1, 0.25, 0.5, 1, 2, 3}
	local function retry(i)
		if self.visit ~= visit or visit.done or visit.settled then return end
		scanVendor(self, visit)
		if delays[i] and not visit.done and not visit.settled then
			C_Timer.After(delays[i], function() retry(i + 1) end)
		end
	end
	retry(1)
end

function Hemlock:MERCHANT_CLOSED()
	self:CloseButtonMenu(true)
	self.visit = nil
	HemlockFrame:Hide()
	-- Buying needs the vendor, crafting does not, so a closed vendor ends the buy phase and
	-- leaves a run that has got as far as crafting alone.
	if self.vendorRun and self.vendorRun.phase == "buying" then
		self:FinishVendorBuy()
	elseif self.vendorRun and self.vendorRun.phase == "planning" then
		-- The spending confirmation was never answered. Clear it, or the check that stops
		-- two runs overlapping would block every later run until a reload.
		StaticPopup_Hide("HEMLOCK_VENDORRUN")
		self.vendorRun = nil
	end

end

function Hemlock:BAG_UPDATE()
	self.displayCounts = nil
	local run = self.vendorRun
	if not HemlockFrame:IsVisible() and not (run and run.phase == "buying") then return end
	if self.bagQueued then return end
	self.bagQueued = true
	C_Timer.After(0, function()
		self.bagQueued = nil
		local current = self.vendorRun
		if current and current.phase == "buying" and self:PurchasesReady(current) then
			self:FinishVendorBuy()
		end
		if not HemlockFrame:IsVisible() then return end
		for _, f in ipairs(self.frames) do
			if f:IsShown() then self:ButtonText(f, f.tooltipText, f.item_type) end
		end
	end)
end

local suffixes = {" X", " IX", " VIII", " VII", " VI", " V", " IV", " III", " II", " I", "I", ""}
function Hemlock:GetPoisonsInInventory(name, display)
	if self.db.profile.options.ignoreLowerRankPoisons then
		local rank = self:GetCachedRank(name)
		if not display and PoisonsWindowReady() then rank = self:GetMaxPoisonRank(name) end
		if rank then return GetItemCount(rank) or 0 end
	end
	-- Display-only fallback. Purchase and crafting decisions always read fresh counts.
	if display and self.displayCounts and self.displayCounts[name] then return self.displayCounts[name] end
	local total = 0
	for _, suffix in ipairs(suffixes) do total = total + (GetItemCount(name .. suffix) or 0) end
	if display then
		self.displayCounts = self.displayCounts or {}
		self.displayCounts[name] = total
	end
	return total
end

-- Run fn with the Poisons window open and loaded, opening it first if needed.
-- Classic used a fixed 0.1s delay; recipes here load asynchronously, so poll briefly.
function Hemlock:WithPoisonsWindow(fn)
	if PoisonsWindowReady() then
		if self.VRLog then self:VRLog("WithPoisonsWindow: already open, running") end
		pcall(self.RefreshRankCache, self)
		local fnOk, fnErr = pcall(fn)
		if not fnOk then self:Print("Hemlock: " .. tostring(fnErr)) end
		return
	end
	local ok, opened = pcall(C_TradeSkillUI.OpenTradeSkill, POISONS_PROFESSION_ID)
	if self.VRLog then self:VRLog("WithPoisonsWindow: OpenTradeSkill ok=%s opened=%s", tostring(ok), tostring(opened)) end
	if not (ok and opened) then
		local castOk, castErr = pcall(CastSpellByName, self.poisonSpellName)
		if self.VRLog then self:VRLog("WithPoisonsWindow: CastSpellByName(%s) ok=%s err=%s",
			tostring(self.poisonSpellName), tostring(castOk), tostring(castErr)) end
	end
	local tries = 0
	local function wait()
		tries = tries + 1
		if PoisonsWindowReady() then
			if self.VRLog then self:VRLog("WithPoisonsWindow: ready after %d tries, running", tries) end
			pcall(self.RefreshRankCache, self) -- note each poison's highest rank while we can
			local fnOk, fnErr = pcall(fn)
			if not fnOk then self:Print("Hemlock: " .. tostring(fnErr)) end
		elseif tries < 25 then
			C_Timer.After(0.1, wait)
		else
			if self.VRLog then self:VRLogWindow("WithPoisonsWindow gave up") end
			self:Print(self:L("poisons_window_failed"))
			-- What we actually saw, so "it would not open" can be told apart from a window
			-- that opened on the wrong profession or never reported itself ready.
			local info = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
			self:Print(("|cff999999shown=%s profession=%s ready=%s openedviaapi=%s|r"):format(
				tostring(ProfessionsFrame and ProfessionsFrame:IsShown()),
				tostring(info and info.professionID),
				tostring(C_TradeSkillUI.IsTradeSkillReady and C_TradeSkillUI.IsTradeSkillReady()),
				tostring(opened)))
		end
	end
	C_Timer.After(0.1, wait)
end

-- Remember which rank a poison resolved to, so the UI can show it when the Poisons
-- window is closed - recipes are only readable while that window is open.
function Hemlock:RememberRank(poisonName, rankName, recipeID)
	if not (self.db and self.db.profile) then return end
	self.db.profile.maxRankCache = self.db.profile.maxRankCache or {}
	local old = self.db.profile.maxRankCache[poisonName]
	if old and old.id == recipeID and old.name == rankName then return end
	self.db.profile.maxRankCache[poisonName] = { name = rankName, id = recipeID }
	self.displayCounts = nil
end

-- The highest rank we last saw learned, without needing the Poisons window open.
function Hemlock:GetCachedRank(poisonName)
	local cache = self.db and self.db.profile and self.db.profile.maxRankCache
	local entry = cache and cache[poisonName]
	if entry then return entry.name, entry.id end
end

-- Re-read every tracked poison's highest rank. Only meaningful while the Poisons window
-- is open, so it's called right after anything that opens it.
local rankNumbers = {}
for i, roman in ipairs({"I","II","III","IV","V","VI","VII","VIII","IX","X","XI","XII","XIII","XIV","XV","XVI","XVII","XVIII","XIX","XX"}) do
	rankNumbers[roman] = i
end

function Hemlock:RankIndex()
	if self.rankIndex then return self.rankIndex end
	local index = {}
	for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
		local info = C_TradeSkillUI.GetRecipeInfo(id)
		if info and info.learned and info.name then
			local base = StripPoisonRank(info.name)
			local rank = rankNumbers[info.name:match("%s+([IVX]+)$")] or 0
			if not index[base] or rank > index[base].rank then
				index[base] = {rank = rank, name = info.name, id = id}
			end
		end
	end
	self.rankIndex = index
	C_Timer.After(0, function() if self.rankIndex == index then self.rankIndex = nil end end)
	return index
end

function Hemlock:RefreshRankCache()
	if not PoisonsWindowReady() then return end
	local index = self:RankIndex()
	for name in pairs(self.db.profile.poisonRequirements or {}) do
		local entry = index[name]
		if entry then
			self:RememberRank(name, entry.name, entry.id)
			self:ReadRecipeLive(name, entry.id)
		end
	end
end

function Hemlock:GetMaxPoisonRank(name)
	if PoisonsWindowReady() then
		local entry = self:RankIndex()[name]
		if entry then
			self:RememberRank(name, entry.name, entry.id)
			return entry.name, entry.id
		end
	end
	return self:GetCachedRank(name)
end

function Hemlock:GetNeededPoisons(name, frame, immediate)
	if self.vendorRun then self:Print(self:L("vr_inprogress")); return end
	local recipe, status = self:ReadRecipeLive(name)
	if not recipe then
		self:Print(self:L(status == "notlearned" and "poison_not_learned" or "vr_unreadable", name))
		return
	end
	local short = (self.db.profile.poisonRequirements[name] or 0) - self:GetPoisonsInInventory(name)
	if short <= 0 then self:PrintMessage(self:L("vr_nothing")); return end
	local crafts = math.ceil(short / recipe.makes)
	local need, stocked = {}, true
	for _, r in ipairs(recipe.reagents) do
		need[r.id] = (need[r.id] or 0) + crafts * r.count
		if GetItemCount(r.id) < need[r.id] then stocked = false end
	end
	if stocked then
		-- Opening a profession asynchronously loses the original hardware click.
		self.vendorRun = {phase = "asking", mode = "make", plan = {{
			name = name, wanted = self.db.profile.poisonRequirements[name],
			have = self:GetPoisonsInInventory(name), recipe = recipe,
		}}, index = 0, made = {}, missing = {}, spent = 0}
		if immediate then
			local run = self.vendorRun
			run.index = 1
			run.pending = {name = name, recipe = recipe, toMake = crafts}
			self:DoPendingCraft()
		else
			self:AskNextCraft()
		end
	else
		self:OrderItems(need, name, frame)
	end
end

function Hemlock:L(str, ...)
	local s = nil
	if HemlockLocalization[GetLocale()] and HemlockLocalization[GetLocale()][str] then
		s = HemlockLocalization[GetLocale()][str]
	elseif HemlockLocalization["enUS"] and HemlockLocalization["enUS"][str] then
		s = HemlockLocalization["enUS"][str]
	else
		s = "INVALID LOCALIZATION KEY: " .. str
	end
	for i = 1, select("#", ...) do
		local value = tostring(select(i, ...))
		s = gsub(s, "$S", function() return value end, 1)
	end
	return s
end

-- Classic Hemlock scanned tooltips to cache poison data. The modern profession API loads
-- recipes along with the window, so "scan" now just opens the Poisons window.
function Hemlock:ScanPoisons()
	self:WithPoisonsWindow(function() self:Print(self:L("scan_not_needed")) end)
end

if not A_AM or not A_AM.ActMod or not A_AM.ActMod.SetChfg then return end
local mod = A_AM.ActMod
local S = mod.Studio
local o = S.options
local selected, folder = nil, 'Избранное'
local function add(kind,parent,height)
    local p = vgui.Create(kind,parent)
    p:Dock(TOP)
    p:DockMargin(6,3,6,2)
    p:SetTall(height or 28)
    return p
end
local function section(parent,title)
    local label = add('DLabel',parent,28)
    label:SetFont('DermaDefaultBold')
    label:SetTextColor(Color(117,226,223))
    label:SetText(title)
    return label
end
local function button(parent,title,fn)
    local b = add('DButton',parent)
    b:SetText(title)
    b.DoClick = fn
    b:SetTextColor(color_white)
    b.Paint = function(self,w,h)
        draw.RoundedBox(5,0,0,w,h,self:IsDown() and Color(15,102,108) or self:IsHovered() and Color(38,121,132) or Color(57,73,87))
        if self:IsHovered() then draw.RoundedBox(2,0,3,3,h-6,Color(106,230,212)) end
    end
    return b
end
local function check(parent,title,key)
    local c = add('DCheckBoxLabel',parent,22)
    c:SetText(title)
    c:SetValue(o[key] and 1 or 0)
    c.OnChange = function(_,v) o[key]=v S.Save() end
end
local function slider(parent,title,key,low,high,default,places)
    local s = add('DNumSlider',parent,32)
    s:SetText(title)
    s:SetMinMax(low,high)
    s:SetDecimals(places or 0)
    s:SetValue(o[key] or default)
    s.OnValueChanged = function(_,v) o[key]=math.Round(v,places or 0) S.Save() end
    return s
end
local function combo(parent,values,current,fn)
    local c = add('DComboBox',parent)
    c:SetSortItems(false)
    for _,pair in ipairs(values) do c:AddChoice(pair[2],pair[1],current == pair[1]) end
    c.OnSelect = function(_,_,_,v) fn(v) end
    return c
end
local function prompt(title,fn)
    Derma_StringRequest('ActMod+',title,'',function(name)
        name = utf8.sub(string.Trim(name),1,40)
        if name ~= '' then fn(name) S.Save() end
    end,nil,'Сохранить','Отмена')
end
local function choose(tbl,fn,remove)
    local m = DermaMenu()
    if not next(tbl) then m:AddOption('Пока пусто') end
    for name,value in SortedPairs(tbl) do
        m:AddOption(tostring(name),function() fn(value,name) end)
    end
    if remove and next(tbl) then
        local sub = m:AddSubMenu('Удалить')
        for name in SortedPairs(tbl) do
            sub:AddOption(tostring(name),function() tbl[name]=nil S.Save() end)
        end
    end
    m:Open()
end
local function pick()
    if selected then return selected.id end
    chat.AddText('ActMod+  Сначала выберите танец в каталоге')
end
local function actions(parent)
    button(parent,'Танцевать',function() S.Play(pick()) end)
    button(parent,'Остановиться',function() S.Send('stop') end)
end
local function library(page)
    if not o.folders[folder] then folder='Избранное' end
    local side = vgui.Create('DScrollPanel',page)
    side:Dock(RIGHT)
    side:SetWide(280)
    local preview = add('DModelPanel',side,200)
    local rotation = 0
    preview.OnMousePressed = function(self,key)
        if key == MOUSE_LEFT then self.drag=gui.MouseX() self:MouseCapture(true) end
    end
    preview.OnMouseReleased = function(self) self.drag=nil self:MouseCapture(false) end
    preview.OnCursorMoved = function(self)
        if not self.drag or not IsValid(self:GetEntity()) then return end
        local x = gui.MouseX()
        rotation,self.drag = rotation+(x-self.drag)*.7,x
        self:GetEntity():SetAngles(Angle(0,rotation,0))
    end
    preview.OnMouseWheeled = function(self,delta)
        local pos = self:GetCamPos()
        self.AMPZoom = math.Clamp((self.AMPZoom or 1.65)-delta*.12,.7,3)
        pos.x = LocalPlayer():OBBMaxs().z*self.AMPZoom
        self:SetCamPos(pos)
        return true
    end
    local title = add('DPanel',side,36)
    title.Paint = function() end
    local icon = vgui.Create('DImage',title)
    icon:Dock(LEFT)
    icon:SetWide(36)
    local caption = section(title,'Выберите танец')
    caption:Dock(FILL)
    local function show(row)
        if not row or preview.AMPClip and preview.AMPClip.id==row.id then return end
        local valid = S.Preview(preview,row.id)
        preview:SetVisible(valid)
        if valid then preview:GetEntity():SetAngles(Angle(0,rotation,0)) end
        caption:SetText(row.name)
        caption:SetTooltip(row.id)
        icon:SetImage(row.icon or 'icon16/music.png','icon16/music.png')
        if not row.ok then caption:SetText('Нет анимации у этой модели') end
    end
    local function selectRow(row) selected=row show(row) end
    if selected then show(selected) end
    actions(side)
    local q = add('DTextEntry',page,32)
    q:SetPlaceholderText('Поиск на русском или английском')
    local filter = add('DComboBox',page)
    filter:SetSortItems(false)
    local list = vgui.Create('DListView',page)
    list:Dock(FILL)
    list:DockMargin(6,4,6,6)
    list:SetMultiSelect(false)
    list:AddColumn('Танец')
    list:AddColumn('Набор'):SetFixedWidth(100)
    list:AddColumn('Модель'):SetFixedWidth(65)
    list:AddColumn('Сек.'):SetFixedWidth(52)
    local catalog,byID,packs = S.Catalog(),{},{}
    for _,row in ipairs(catalog) do byID[row.id]=row packs[row.pack]=true end
    local controls = add('DPanel',page,25)
    local back,forward = vgui.Create('DButton',controls),vgui.Create('DButton',controls)
    back:Dock(LEFT)
    back:SetText('Назад')
    forward:Dock(RIGHT)
    forward:SetText('Далее')
    local info = vgui.Create('DLabel',controls)
    info:Dock(FILL)
    info:SetContentAlignment(5)
    info:SetTextColor(color_black)
    if o.folder and o.folders[o.folder] then folder=o.folder end
    local category,offset = o.filter or 'all',0
    if category:sub(1,5)=='pack_' and not packs[category:sub(6)] then category='all' end
    local initial = true
    if o.query then q:SetValue(o.query) end
    local matches, lastQuery
    local function fill(keep)
        if not IsValid(list) then return end
        local query = S.Lower(string.Trim(q:GetValue()))
        if not keep or lastQuery ~= query then
            matches, lastQuery, offset = {}, query, initial and (o.offset or 0) or 0
            local function append(row)
                if row and S.Matches(row,query) then matches[#matches+1] = row end
            end
            if category == 'recent' then
                for _,id in ipairs(o.recent) do if not o.hidden[id] then append(byID[id]) end end
            else
                for _,row in ipairs(catalog) do
                    local hidden = o.hidden[row.id]
                    if category == 'hidden' and hidden or not hidden and (category == 'all'
                        or category == 'favorites' and o.folders[folder][row.id]
                        or category == 'sound' and mod.HaseTablSounds and mod.HaseTablSounds[row.id]
                        or category == 'props' and row.props or category == 'walk' and row.moving
                        or category == 'pack_'..row.pack) then append(row) end
                end
            end
        end
        list:Clear()
        local count = #matches
        if offset >= count then offset = 0 end
        o.filter, o.query, o.offset = category, query, offset
        if not initial then o.scroll.list=0 S.Save() end
        initial=false
        for i = offset + 1, math.min(count,offset+48) do
            local row = matches[i]
            local line = list:AddLine(row.name,row.pack,row.ok and 'Да' or 'Нет',row.duration and string.format('%.1f',row.duration) or '?')
            line.item = row
            line.OnCursorEntered = function() preview.hoverRow=row show(row) end
            line.OnCursorExited = function()
                if preview.hoverRow==row then preview.hoverRow=nil end
                timer.Simple(0,function()
                    if IsValid(preview) and not preview.hoverRow and selected and selected~=row then show(selected) end
                end)
            end
            line.ampContext = function()
                local m=DermaMenu()
                m:AddOption(o.hidden[row.id] and 'Вернуть в каталог' or 'Скрыть из каталога',function()
                    o.hidden[row.id] = not o.hidden[row.id] or nil
                    fill()
                end)
                m:Open()
            end
            line:SetTooltip(row.id)
        end
        info:SetText(string.format('%d из %d',math.min(count,offset+48),count))
        back:SetEnabled(offset>0)
        forward:SetEnabled(offset+48<count)
    end
    back.DoClick = function() offset=math.max(0,offset-48) fill(true) end
    forward.DoClick = function() offset=offset+48 fill(true) end
    local function choice(name,id) filter:AddChoice(name,id,id==category) end
    choice('Все танцы','all')
    choice('Недавние','recent')
    choice('Текущая папка','favorites')
    choice('С музыкой','sound')
    choice('С предметами','props')
    choice('С перемещением','walk')
    choice('Скрытые','hidden')
    for pack in SortedPairs(packs) do choice(pack,'pack_'..pack) end
    filter.OnSelect = function(_,_,_,v) category=v fill() end
    q.OnChange = function() timer.Create('AMP.Search',0.15,1,fill) end
    list.OnRowRightClick = function(_,_,line) if line.ampContext then line.ampContext() end end
    list.OnRowSelected = function(_,_,line) selectRow(line.item) end
    list.DoDoubleClick = function(_,_,line) S.Play(line.item.id) end
    fill()
    if list.VBar then
        timer.Simple(0,function() if IsValid(list) then list.VBar:SetScroll(o.scroll.list or 0) end end)
        list.OnRemove = function(self)
            if IsValid(self.VBar) then o.scroll.list=self.VBar:GetScroll() S.Save() end
        end
    end
    local folders
    local function switch(name)
        folder = name
        o.folder = name
        folders:SetText('Папка  /  '..folder)
        category = 'favorites'
        filter:SetValue('Текущая папка')
        fill()
    end
    folders = button(side,'Папка  /  '..folder,function()
        choose(o.folders,function(_,name) switch(name) end)
    end)
    button(side,'Новая папка',function()
        prompt('Название папки',function(name) o.folders[name]=o.folders[name] or {} switch(name) end)
    end)
    button(side,'Добавить в папку или убрать',function()
        local id = pick()
        if not id then return end
        local tbl = o.folders[folder]
        tbl[id] = not tbl[id] or nil
        S.Save()
        fill()
        chat.AddText(tbl[id] and 'Добавлено в папку' or 'Убрано из папки')
    end)
    button(side,'Добавить слово для поиска',function()
        local id = pick()
        if id then prompt('Своя подпись',function(name) o.aliases[id]=name fill() end) end
    end)
    section(side,'Колесо ActMod+   /   Перетащите для обмена')
    local grid = add('DIconLayout',side,168)
    grid:SetSpaceX(3)
    grid:SetSpaceY(3)
    local slots = {}
    local function refreshSlots()
        for i,b in ipairs(slots) do
            local id = S.Wheel()[i]
            b:SetText(i .. '  ' .. (id and utf8.sub(S.Name(id),1,12) or 'Пусто'))
        end
    end
    combo(side,{{1,'Страница 1'},{2,'Страница 2'},{3,'Страница 3'},{4,'Страница 4'},{5,'Страница 5'}},o.page or 1,function(page)
        o.page=page refreshSlots() S.Save()
    end)
    for i=1,8 do
        local b = grid:Add('DButton')
        slots[i],b.index = b,i
        b:SetSize(118,34)
        b:Droppable('AMP.Wheel')
        b:Receiver('AMP.Wheel',function(_,panels,dropped)
            if not dropped then return end
            local j,slotsPage = panels[1].index,S.Wheel()
            slotsPage[i],slotsPage[j] = slotsPage[j],slotsPage[i]
            refreshSlots() S.Save()
        end)
        b.DoRightClick = function() S.Wheel()[i]=nil refreshSlots() S.Save() end
        b.DoClick = function() if selected then S.Wheel()[i]=selected.id refreshSlots() S.Save() end end
    end
    refreshSlots()
    button(side,'Назначить на колесо ActMod+',function()
        local id = pick()
        if not id then return end
        local m = DermaMenu()
        for i=1,8 do
            local prev = S.Wheel()[i]
            m:AddOption(i .. '  /  ' .. (prev and S.Name(prev) or 'Пусто'),function() S.Wheel()[i]=id refreshSlots() S.Save() end)
        end
        m:Open()
    end)
    section(side,'Клавиша для выбранного танца')
    local binder = add('DBinder',side)
    binder.OnChange = function(_,key)
        if selected and key > 0 then o.binds[key] = selected.id S.Save() end
    end
    button(side,'Снять привязку клавиши',function()
        local menu = DermaMenu()
        for key,id in pairs(o.binds) do
            menu:AddOption((input.GetKeyName(key) or '?') .. '  /  ' .. S.Name(id),function() o.binds[key]=nil S.Save() end)
        end
        menu:Open()
    end)
    section(side,'Клавиша колеса ActMod+')
    local radial = add('DBinder',side)
    radial:SetValue(o.wheelKey or 0)
    radial.OnChange = function(_,key) o.wheelKey=key S.Save() end
end

local function playback(panel)
    section(panel,'Танец из каталога')
    actions(panel)
    if game.SinglePlayer() then
        local function control(mode,value) S.Send('control',{mode=mode,value=value}) end
        section(panel,'Время анимации')
        local status = section(panel,'')
        status.Think = function(label)
            local state = LocalPlayer().ActModClock
            label:SetText(state and string.format('%.2f из %.2f с    /    скорость %.2f',mod.DanceClock.Phase(state,CurTime())*state.duration,state.duration,state.rate) or 'Сначала запустите танец')
        end
        slider(panel,'Скорость', 'rate',0.1,3,1,2)
        button(panel,'Продолжить с выбранной скоростью',function() control('speed',o.rate or 1) end)
        button(panel,'Пауза',function() control('pause') end)
        button(panel,'На один кадр вперёд',function() control('step') end)
        local seek = add('DNumberWang',panel)
        seek:SetMinMax(0,3600)
        seek:SetDecimals(2)
        button(panel,'Перейти к секунде',function() control('seek',seek:GetValue()) end)
        button(panel,'Вернуться к обычному танцу',function() control('reset') end)
    else
        section(panel,'Одинаковые танцы синхронизируются автоматически')
    end
    section(panel,'Звук и танцы игроков')
    check(panel,'Показывать название танца над игроком','names')
    check(panel,'Повторять танец игрока под прицелом по E','useJoin')
    slider(panel,'Музыка, %','musicVolume',0,100,100)
    slider(panel,'Звуковые эффекты, %','effectsVolume',0,100,100)
    check(panel,'Плавно гасить музыку при остановке','fade')
    check(panel,'Сглаживать изменения громкости','smoothVolume')
    check(panel,'Приглушать музыку за стенами','walls')
    check(panel,'Объёмный звук других игроков со следующего танца','spatial')
    check(panel,'Использовать обычный звук ActMod со следующего танца','native')
    local target = LocalPlayer()
    local values = {}
    for _,p in player.Iterator() do values[#values+1]={p,p:Nick()} end
    local volume
    combo(panel,values,target,function(p)
        target=p
        if IsValid(p) then volume:SetValue(S.Gain(p)*100) end
    end)
    volume = add('DNumSlider',panel,36)
    volume:SetText('Громкость игрока')
    volume:SetMinMax(0,100)
    volume:SetDecimals(0)
    volume:SetValue(S.Gain(target)*100)
    volume.OnValueChanged = function(_,v)
        if IsValid(target) then o.volume[S.VolumeKey(target)]=math.Round(v) S.Save() end
    end
    button(panel,'Выключить или вернуть звук игрока',function() volume:SetValue(volume:GetValue()>0 and 0 or 100) end)
    button(panel,'Повторить танец игрока',function()
        if IsValid(target) and target:A_ActMod_GetIsAct() then S.Play(S.Dance(target)) end
    end)
end

local shapes = {{'circle','Круг'},{'rows','Ряды'},{'stagger','Шахматный порядок'},{'line','Линия'},{'heart','Сердце'},{'star','Звезда'},{'spiral','Спираль'},{'arc','Полукруг'}}
local function partners(panel)
    local selection = {}
    local function send(mode,list)
        local ids = {}
        for b in pairs(selection) do if IsValid(b) then ids[#ids+1]=b:EntIndex() end end
        if next(selection) and #ids==0 then return chat.AddText('ActMod+  Обновите список партнёров') end
        S.Send('bots',{mode=mode,list=list,count=o.count or 4,gap=o.gap or 60,shape=o.shape or 'circle',
            selection=ids,copy=o.copyLook,radius=o.radius,models=o.randomModels,mirror=o.mirror,wave=o.wave or 0,id=selected and selected.id,speed=o.speed or 35})
    end
    section(panel,'Dance Partner    /    Расстановка вокруг вас')
    combo(panel,shapes,o.shape or 'circle',function(v) o.shape=v S.Save() end)
    slider(panel,'Число новых партнёров','count',1,32,4)
    slider(panel,'Интервал','gap',32,160,60)
    slider(panel,'Задержка волны в секундах','wave',0,1,0,2)
    slider(panel,'Радиус вечеринки','radius',64,480,160)
    check(panel,'Зеркальные движения','mirror')
    check(panel,'Скопировать мою внешность при создании','copyLook')
    check(panel,'Скрыть чужих партнёров у меня','hideOthers')
    button(panel,'Показать расстановку на земле на 10 секунд',function()
        S.layoutUntil=CurTime()+10
        S.window:Close()
    end)
    check(panel,'Случайные модели при создании','randomModels')
    button(panel,'Создать партнёров с настройками инструмента',function() send('spawn') end)
    section(panel,'Выбор партнёров   /   Без выделения меняются все ваши партнёры')
    local selectedCount=section(panel,'Выбраны все')
    button(panel,'Отметить партнёров',function()
        local menu = DermaMenu()
        local function update()
            selectedCount:SetText(next(selection) and 'Выбрано  '..table.Count(selection) or 'Выбраны все')
        end
        menu:AddOption('Все мои партнёры',function() selection={} update() end)
        for _,b in ipairs(ents.FindByClass('sent_dance_partner')) do
            if b:GetNWEntity('AMPOwner')==LocalPlayer() then
                local option=menu:AddOption('#'..b:EntIndex()..'  '..b:GetModel(),function()
                    selection[b]=not selection[b] or nil
                    update()
                end)
                option:SetChecked(selection[b] or false)
            end
        end
        menu:Open()
    end)
    button(panel,'Плавно перестроить',function() send('layout') end)
    button(panel,'Скопировать мою модель, скин и одежду',function() send('appearance') end)
    button(panel,'Заменить модель на выбранную в инструменте',function() send('model') end)
    button(panel,'Смотреть на точку под прицелом',function() send('look') end)
    button(panel,'Вернуть обычное направление взгляда',function() send('unlook') end)
    button(panel,'Разбиться на пары для выбранного танца',function() if pick() then send('pairs') end end)
    button(panel,'Применить интервал, зеркало и волну без перестроения',function() send('style') end)
    section(panel,'Самостоятельный танец из каталога')
    button(panel,'Назначить партнёру под прицелом',function() if pick() then send('solo') end end)
    button(panel,'Назначить выбранным партнёрам',function() if pick() then send('all') end end)
    button(panel,'Каждому свой случайный танец',function() send('random') end)
    button(panel,'Снова повторять за мной',function() send('link') end)
    section(panel,'Маршрут по точкам на земле')
    slider(panel,'Скорость на маршруте','speed',5,90,35)
    button(panel,'Добавить точку под прицелом',function() send('point') end)
    button(panel,'Идти по кругу через все точки',function() send('route') end)
    button(panel,'Очистить маршрут и вернуть обычное движение',function() send('clear') end)
    section(panel,'Сохранённые расстановки')
    button(panel,'Сохранить моих партнёров',function()
        prompt('Название расстановки',function(name) S.saving=name send('save') end)
    end)
    button(panel,'Создать по сохранённой расстановке',function()
        choose(o.troupes,function(list) send('restore',list) end,true)
    end)
end
local modes = {{'normal','Обычная камера ActMod'},{'fixed','Относительно игрока'},{'world','Относительно карты'},{'external','Камера другого аддона'},{'orbit','Пролёт по кругу'},
    {'group','Вся группа в кадре'},{'auto','По движению танца'},{'free','Свободная камера (WASD, пробел, Ctrl)'}}
local timeline = {}
local function film(panel)
    section(panel,'Камера во время танца')
    combo(panel,modes,o.camera or 'normal',function(v) o.camera=v S.Save() end)
    slider(panel,'Расстояние','zoom',45,550,140)
    slider(panel,'Высота','height',-24,180,24)
    slider(panel,'Поворот','angle',-180,180,0)
    slider(panel,'Поле зрения','fov',30,110,75)
    check(panel,'Скрывать HUD во время танца','hide')
    check(panel,'Учитывать рост модели в режимах ActMod+','autoSize')
    check(panel,'Плавно возвращать камеру','returnCamera')
    check(panel,'Скрывать игроков, перекрывающих обзор','clearView')
    button(panel,'Применять этот ракурс к выбранному танцу',function()
        local id=pick()
        if id then o.danceViews[id]=S.Camera() S.Save() end
    end)
    button(panel,'Вернуть общую камеру для выбранного танца',function()
        local id=pick()
        if id then o.danceViews[id]=nil S.Save() end
    end)
    button(panel,'Сохранить ракурс',function()
        prompt('Название ракурса',function(name) o.cameras[name]=S.Camera() end)
    end)
    button(panel,'Выбрать ракурс',function()
        choose(o.cameras,function(v) S.SetCamera(v) S.Open(4) end,true)
    end)
    section(panel,'Локальные эффекты')
    check(panel,'Цветная подсветка','light')
    check(panel,'Светящийся пол','floor')
    check(panel,'Огоньки вокруг персонажа','spark')
    slider(panel,'Начальный оттенок','hue',0,359,175)
    section(panel,'Сцена    /    Только камера и свет')
    local seconds = add('DNumberWang',panel)
    seconds:SetMinMax(0,600)
    seconds:SetDecimals(2)
    local list = add('DListView',panel,130)
    list:AddColumn('Секунда')
    list:AddColumn('Камера')
    list:AddColumn('Расстояние')
    local function refresh()
        list:Clear()
        for i,cue in ipairs(timeline) do
            local name = cue.camera
            for _,m in ipairs(modes) do if m[1] == name then name=m[2] end end
            list:AddLine(cue.at,name,cue.zoom).cue = i
        end
    end
    refresh()
    button(panel,'Добавить текущий ракурс и свет на выбранную секунду',function()
        local at = seconds:GetValue()
        for i,cue in ipairs(timeline) do if cue.at == at then table.remove(timeline,i) break end end
        timeline[#timeline+1] = S.Cue(at)
        table.sort(timeline,function(a,b) return a.at < b.at end)
        refresh()
    end)
    button(panel,'Удалить выбранную точку',function()
        local _,line = list:GetSelectedLine()
        if line then table.remove(timeline,line.cue) refresh() end
    end)
    button(panel,'Сохранить сцену',function()
        prompt('Название сцены',function(name) o.scenes[name]=table.Copy(timeline) end)
    end)
    button(panel,'Открыть сцену',function() choose(o.scenes,function(t) timeline=table.Copy(t) refresh() end,true) end)
    button(panel,'Показать сцену',function()
        if #timeline > 0 then S.StartScene(timeline) S.window:Close() end
    end)
    button(panel,'Закончить показ сцены',S.EndScene)
end

local function settings(panel)
    section(panel,'Настройки этого сервера')
    check(panel,'Режим экономии ресурсов для большой толпы','low')
    check(panel,'Упрощать свет и частицы при снижении FPS','adaptive')
    check(panel,'Показывать FPS, память Lua и сдвиг анимации','monitor')
    section(panel,'Дополнительные настройки моделей')
    check(panel,'Сглаживать переходы между позами','blend')
    check(panel,'Подстраивать стопы под поверхность','feet')
    check(panel,'Фиксировать опорную стопу и не давать ей уходить под пол (нужна подстройка стоп)','plant')
    check(panel,'Добавить инерцию костям волос и одежды','cloth')
    check(panel,'Повторять мимику, моргать и двигать глазами у партнёров','face')
    check(panel,'Подстраивать положение предметов под длину руки','grip')
    section(panel,'Настройки и резервная копия')
    button(panel,'Сбросить отдельный раздел',function()
        local groups={
            ['Камера и свет']={'camera','zoom','height','angle','fov','light','spark','floor','hue','autoSize','returnCamera','clearView','hide'},
            ['Звук']={'musicVolume','effectsVolume','fade','smoothVolume','walls','spatial','native','volume'},
            ['Партнёры']={'shape','count','gap','wave','radius','copyLook','mirror','randomModels','speed','hideOthers'},
            ['Модели']={'blend','feet','plant','cloth','face','grip'},
            ['Производительность']={'low','monitor','adaptive'}
        }
        choose(groups,function(keys,name)
            Derma_Query('Сбросить раздел '..name..'?','ActMod+','Сбросить',function()
                for _,k in ipairs(keys) do o[k]=k=='volume' and {} or nil end
                S.Defaults() S.Save() S.Open(5)
            end,'Отмена')
        end)
    end)
    button(panel,'Восстановить предыдущие настройки',function()
        Derma_Query('Загрузить резервную копию для этого сервера?','ActMod+','Восстановить',S.Restore,'Отмена')
    end)
    section(panel,'Диагностика')
    button(panel,'Проверить модель, танцы и значки',function()
        local rows = S.Catalog()
        local bad, missing = 0,0
        for _, row in ipairs(rows) do
            S.CheckAssets(row.id)
            if not row.ok then bad=bad+1 print('[ActMod+] Нет анимации ' .. row.seq) end
            if not row.icon then missing=missing+1 print('[ActMod+] Нет значка ' .. row.id) end
        end
        Derma_Message(string.format('Модель %s\nТанцев %d\nБез анимации %d\nБез значка %d\nПодробности в консоли',LocalPlayer():GetModel(),#rows,bad,missing),'ActMod+','Закрыть')
    end)
    button(panel,'Проверить возможные конфликты с исходными аддонами',function()
        local ids = {['2538387266']=true,['2615656036']=true,['3803403878']=true}
        local found = {}
        for _, item in ipairs(engine.GetAddons()) do
            if item.mounted and ids[tostring(item.wsid)] then found[#found+1]=item.title end
        end
        Derma_Message(#found>0 and 'Также подключены\n' .. table.concat(found,'\n') or 'Отдельные исходные аддоны не обнаружены','ActMod+','Закрыть')
    end)
    button(panel,'Тест на 100 локальных моделях (10 с) или остановка теста',function()
        S.Test(selected and selected.id)
        S.window:Close()
    end)
    button(panel,'Обновить каталог',function() S.catalog=nil S.Open(1) end)
end

local pages = {
    {'Танцы',library,'icon16/music.png'},
    {'Управление',playback,'icon16/control_play_blue.png'},
    {'Dance Partner',partners,'icon16/group.png'},
    {'Камера и свет',film,'icon16/camera.png'},
    {'Настройки',settings,'icon16/cog.png'}
}
function S.Open(tab)
    if IsValid(S.window) then S.window:Remove() end
    tab = tab or o.lastTab or 1
    if not IsValid(LocalPlayer()) or not mod.GTabActO then return end
    local f = vgui.Create('DFrame')
    S.window = f
    f:SetTitle('ActMod+')
    f:SetSize(math.min(950,ScrW()-24),math.min(720,ScrH()-24))
    f:Center()
    f:MakePopup()
    f:SetDeleteOnClose(true)
    local tabs = vgui.Create('DPropertySheet',f)
    tabs:Dock(FILL)
    for i,desc in ipairs(pages) do
        local panel = vgui.Create(i == 1 and 'DPanel' or 'DScrollPanel',tabs)
        panel.Paint = function(_,w,h) draw.RoundedBox(4,0,0,w,h,Color(40,48,57)) end
        local sheet = tabs:AddSheet(desc[1],panel,desc[3])
        desc[2](panel)
        sheet.Tab.ampTab = i
        if i>1 then
            timer.Simple(0,function() if IsValid(panel) then panel:GetVBar():SetScroll(o.scroll[i] or 0) end end)
            panel.OnRemove = function(self)
                local bar=self:GetVBar()
                if not IsValid(bar) then return end
                local offset=bar:GetScroll()
                if (o.scroll[i] or 0)~=offset then o.scroll[i]=offset S.Save() end
            end
        end
        if i == tab then tabs:SetActiveTab(sheet.Tab) end
    end
    tabs.OnActiveTabChanged = function(_,_,current)
        if current.ampTab then o.lastTab=current.ampTab S.Save() end
    end
end
concommand.Add('actmod_studio',function() S.Open() end)
concommand.Add('actmod_camera_reset',function()
    S.EndScene()
    o.hide,o.camera = false,'normal'
    S.Save()
end)
local wheel, keys = nil,{}
local function beginWheel()
    if wheel or gui.IsGameUIVisible() or vgui.CursorVisible() or LocalPlayer():IsTyping() then return end
    wheel = vgui.Create('DPanel')
    wheel:SetSize(ScrW(),ScrH())
    wheel:MakePopup()
    wheel:SetKeyboardInputEnabled(false)
    local cx,cy = ScrW()/2,ScrH()/2
    input.SetCursorPos(cx,cy)
    wheel.OnMouseWheeled = function(_,delta) S.ChangePage(-delta) return true end
    wheel.Paint = function(self)
        draw.SimpleText((o.page or 1)..' / 5','DermaDefaultBold',cx,cy,color_white,1,1)
        local x,y = gui.MouseX()-cx,gui.MouseY()-cy
        self.slot = (x*x+y*y > 38^2) and math.floor((math.atan2(y,x)+math.pi/2)*4/math.pi+0.5)%8+1 or nil
        for i=1,8 do
            local a = (i-1)*math.pi/4
            local px,py = cx+math.sin(a)*210,cy-math.cos(a)*150
            local id = S.Wheel()[i]
            draw.RoundedBox(7,px-78,py-19,156,38,self.slot == i and Color(18,138,140) or Color(36,43,51,240))
            draw.SimpleText(id and utf8.sub(S.Name(id),1,22) or tostring(i),'DermaDefaultBold',px,py,color_white,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER)
        end
    end
end
local function releaseWheel(cancel)
    if not IsValid(wheel) then wheel=nil return end
    local id = S.Wheel()[wheel.slot]
    wheel:Remove()
    wheel = nil
    if not cancel and id then S.Play(id) end
end
concommand.Add('+actmod_plus_wheel',beginWheel)
concommand.Add('-actmod_plus_wheel',function() releaseWheel(false) end)
hook.Add('Think','AMP.Keys',function()
    if not IsValid(LocalPlayer()) or not wheel and not next(o.binds) and (o.wheelKey or 0) <= 0 then return end
    if gui.IsGameUIVisible() or LocalPlayer():IsTyping() or not system.HasFocus() then
        if wheel then releaseWheel(true) end
        return
    end
    local key = o.wheelKey
    if key and key > 0 then
        local down = input.IsKeyDown(key)
        if down and not keys[key] then beginWheel() elseif not down and keys[key] then releaseWheel(false) end
        keys[key] = down
    end
    for code,id in pairs(o.binds) do
        if code ~= key then
            local down = input.IsKeyDown(code)
            if down and not keys[code] and not vgui.CursorVisible() and not gui.IsConsoleVisible() then S.Play(id) end
            keys[code] = down
        end
    end
end)

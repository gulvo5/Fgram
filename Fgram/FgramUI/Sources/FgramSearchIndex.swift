import Foundation

public enum FgramSectionId: String, CaseIterable, Sendable {
    case appearance
    case ghost
    case profiles
    case tabs
    case folders
    case chatList
    case stories
    case camera
    case messages
    case voice
    case plugins
}

public struct FgramSearchableItem: Identifiable, Sendable {
    public let id: String
    public let section: FgramSectionId
    public let title: String
    public let keywords: [String]

    public init(id: String, section: FgramSectionId, title: String, keywords: [String]) {
        self.id = id
        self.section = section
        self.title = title
        self.keywords = keywords
    }
}

public enum FgramSearchIndex {
    public static let allItems: [FgramSearchableItem] = [
        // Внешний вид
        FgramSearchableItem(id: "theme_style", section: .appearance, title: "Чёрно-белая палитра", keywords: ["тема", "цвет", "чб", "amoled", "внешний вид"]),
        // Режим призрака
        FgramSearchableItem(id: "ghost_hide_online", section: .ghost, title: "Скрыть свой онлайн", keywords: ["призрак", "онлайн", "оффлайн"]),
        FgramSearchableItem(id: "ghost_always_online", section: .ghost, title: "Всегда показывать статус онлайн", keywords: ["призрак", "онлайн", "всегда"]),
        FgramSearchableItem(id: "ghost_typing", section: .ghost, title: "Скрыть статус набора текста", keywords: ["печатает", "набор", "призрак"]),
        FgramSearchableItem(id: "ghost_rec_video", section: .ghost, title: "Скрыть статус записи видео", keywords: ["видео", "призрак"]),
        FgramSearchableItem(id: "ghost_up_video", section: .ghost, title: "Скрыть статус загрузки видео", keywords: ["загрузка видео", "призрак"]),
        FgramSearchableItem(id: "ghost_rec_voice", section: .ghost, title: "Скрыть статус записи голосового", keywords: ["голосовое", "призрак"]),
        FgramSearchableItem(id: "ghost_up_photo", section: .ghost, title: "Скрыть статус загрузки фото", keywords: ["фото", "призрак"]),
        FgramSearchableItem(id: "ghost_up_file", section: .ghost, title: "Скрыть статус загрузки файла", keywords: ["файл", "документ", "призрак"]),
        FgramSearchableItem(id: "ghost_location", section: .ghost, title: "Скрыть выбор локации", keywords: ["геолокация", "локация", "призрак"]),
        FgramSearchableItem(id: "ghost_contact", section: .ghost, title: "Скрыть статус выбора контакта", keywords: ["контакт", "призрак"]),
        FgramSearchableItem(id: "ghost_game", section: .ghost, title: "Скрыть статус игры", keywords: ["игра", "призрак"]),
        FgramSearchableItem(id: "ghost_rec_round", section: .ghost, title: "Скрыть статус записи кружка", keywords: ["кружок", "призрак"]),
        FgramSearchableItem(id: "ghost_up_round", section: .ghost, title: "Скрыть статус загрузки кружка", keywords: ["кружок", "загрузка", "призрак"]),
        FgramSearchableItem(id: "ghost_stories", section: .ghost, title: "Скрыть статус просмотра историй", keywords: ["сторис", "истории", "призрак"]),
        FgramSearchableItem(id: "ghost_read", section: .ghost, title: "Скрыть статус прочтения сообщения", keywords: ["прочтение", "галочки", "призрак"]),
        // Профили
        FgramSearchableItem(id: "prof_id", section: .profiles, title: "Отображать ID аккаунта в профиле", keywords: ["id", "профиль"]),
        FgramSearchableItem(id: "prof_dc", section: .profiles, title: "Отображать DC аккаунта в профиле", keywords: ["dc", "датацентр", "профиль"]),
        FgramSearchableItem(id: "prof_phone", section: .profiles, title: "Скрыть номер телефона", keywords: ["телефон", "номер", "профиль"]),
        FgramSearchableItem(id: "prof_gifts", section: .profiles, title: "Скрыть вкладку подарки", keywords: ["подарки", "профиль"]),
        FgramSearchableItem(id: "prof_mutual", section: .profiles, title: "Значок что вы оба в контактах", keywords: ["взаимный", "контакты", "профиль"]),
        FgramSearchableItem(id: "prof_date", section: .profiles, title: "Дата создания чата в профиле", keywords: ["дата", "создание", "профиль"]),
        FgramSearchableItem(id: "prof_lastseen", section: .profiles, title: "Точное время захода в сеть", keywords: ["время", "сеть", "профиль"]),
        // Вкладки
        FgramSearchableItem(id: "tabs_calls", section: .tabs, title: "Скрыть вкладку звонки", keywords: ["звонки", "вкладки", "таббар"]),
        FgramSearchableItem(id: "tabs_contacts", section: .tabs, title: "Показывать вкладку контакты", keywords: ["контакты", "вкладки"]),
        FgramSearchableItem(id: "tabs_news", section: .tabs, title: "Скрыть вкладку новости", keywords: ["новости", "вкладки"]),
        FgramSearchableItem(id: "tabs_search", section: .tabs, title: "Кнопка поиска рядом с нижним таббаром", keywords: ["поиск", "таббар"]),
        FgramSearchableItem(id: "tabs_size", section: .tabs, title: "Высота и ширина панели", keywords: ["высота", "ширина", "таббар"]),
        // Папки
        FgramSearchableItem(id: "folders_bottom", section: .folders, title: "Переместить список папок к нижнему таббару", keywords: ["папки", "низ"]),
        FgramSearchableItem(id: "folders_all", section: .folders, title: "Скрыть папку Все чаты", keywords: ["все чаты", "папки"]),
        FgramSearchableItem(id: "folders_last", section: .folders, title: "Открывать последнюю папку при входе", keywords: ["папки", "вход"]),
        // Список чатов
        FgramSearchableItem(id: "list_compact", section: .chatList, title: "Компактный список чатов", keywords: ["компактный", "чаты"]),
        FgramSearchableItem(id: "list_title", section: .chatList, title: "Убрать надпись Чаты в списке чатов", keywords: ["заголовок", "чаты"]),
        FgramSearchableItem(id: "list_prem", section: .chatList, title: "Убрать Premium значок в списке чатов", keywords: ["премиум", "значок"]),
        FgramSearchableItem(id: "list_story_swipe", section: .chatList, title: "Отключить свайп влево для записи сторис", keywords: ["свайп", "сторис"]),
        FgramSearchableItem(id: "list_swipe_actions", section: .chatList, title: "Отключить свайп для взаимодействия с чатом", keywords: ["свайп", "чат"]),
        FgramSearchableItem(id: "list_swipe_delete", section: .chatList, title: "Удаление свайпом", keywords: ["удаление", "свайп"]),
        // Сторисы
        FgramSearchableItem(id: "stories_hide", section: .stories, title: "Скрыть шторку сторисов в списке чатов", keywords: ["шторка", "сторис"]),
        FgramSearchableItem(id: "stories_repost", section: .stories, title: "Репост в историю", keywords: ["репост", "сторис"]),
        // Камера
        FgramSearchableItem(id: "cam_pip", section: .camera, title: "Картинка в картинке", keywords: ["pip", "камера"]),
        FgramSearchableItem(id: "cam_rear", section: .camera, title: "Кружок с задней камеры", keywords: ["кружок", "камера"]),
        FgramSearchableItem(id: "cam_gallery", section: .camera, title: "Камера в галерее", keywords: ["галерея", "камера"]),
        FgramSearchableItem(id: "cam_zoom", section: .camera, title: "Статичный зум", keywords: ["зум", "камера"]),
        FgramSearchableItem(id: "cam_exif", section: .camera, title: "Очищать метаданные", keywords: ["метаданные", "exif", "камера"]),
        // Сообщения
        FgramSearchableItem(id: "msg_deleted", section: .messages, title: "Показывать удалённые сообщения в чате", keywords: ["удаленные", "сообщения"]),
        FgramSearchableItem(id: "msg_del_mine", section: .messages, title: "Не отображать мои удалённые сообщения", keywords: ["удаленные", "мои"]),
        FgramSearchableItem(id: "msg_del_bots", section: .messages, title: "Не отображать удалённые сообщения от ботов", keywords: ["удаленные", "боты"]),
        FgramSearchableItem(id: "msg_del_alpha", section: .messages, title: "Прозрачность удалённых сообщений", keywords: ["прозрачность", "удаленные"]),
        FgramSearchableItem(id: "msg_edited", section: .messages, title: "Показывать оригинальный текст изменённых сообщений", keywords: ["измененные", "оригинал"]),
        FgramSearchableItem(id: "msg_photo_q", section: .messages, title: "Качество фотографий", keywords: ["качество", "фото"]),
        FgramSearchableItem(id: "msg_sticker_size", section: .messages, title: "Размер стикеров", keywords: ["стикеры", "размер"]),
        FgramSearchableItem(id: "msg_sticker_time", section: .messages, title: "Отображать время отправки на стикере", keywords: ["стикер", "время"]),
        FgramSearchableItem(id: "msg_cancel_send", section: .messages, title: "Отмена отправки сообщения", keywords: ["отмена", "отправка", "крестик"]),
        FgramSearchableItem(id: "msg_draft_history", section: .messages, title: "История черновиков", keywords: ["черновики", "история", "draft"]),
        FgramSearchableItem(id: "msg_enter_send", section: .messages, title: "Отправлять сообщение по кнопке Ввод", keywords: ["enter", "ввод", "клавиатура"]),
        FgramSearchableItem(id: "msg_save_ttl", section: .messages, title: "Сохранять одноразовые сообщения", keywords: ["одноразовые", "сохранить"]),
        FgramSearchableItem(id: "msg_counter", section: .messages, title: "Счётчик символов в сообщениях", keywords: ["счетчик", "символы"]),
        FgramSearchableItem(id: "msg_double_edit", section: .messages, title: "Двойной тап для редактирования", keywords: ["двойной тап", "редактировать"]),
        FgramSearchableItem(id: "msg_seconds", section: .messages, title: "Отображать секунды на сообщениях", keywords: ["секунды", "время"]),
        FgramSearchableItem(id: "msg_no_del_anim", section: .messages, title: "Убрать анимацию удаления сообщений", keywords: ["анимация", "удаление"]),
        FgramSearchableItem(id: "msg_no_topic_swipe", section: .messages, title: "Отключить свайпы между топиками", keywords: ["топики", "свайп"]),
        FgramSearchableItem(id: "msg_no_channel_swipe", section: .messages, title: "Отключить свайпы между каналами", keywords: ["каналы", "свайп"]),
        FgramSearchableItem(id: "msg_hide_react", section: .messages, title: "Скрыть реакции", keywords: ["реакции"]),
        FgramSearchableItem(id: "msg_fast_up", section: .messages, title: "Ускорить отправку файлов", keywords: ["отправка", "скорость", "файлы"]),
        FgramSearchableItem(id: "msg_fast_down", section: .messages, title: "Ускорить скачивание файлов", keywords: ["скачивание", "скорость", "файлы"]),
        FgramSearchableItem(id: "msg_border", section: .messages, title: "Светлая обводка на сообщениях", keywords: ["обводка", "сообщения"]),
        FgramSearchableItem(id: "msg_semi_trans", section: .messages, title: "Полупрозрачные сообщения", keywords: ["полупрозрачные", "сообщения"]),
        FgramSearchableItem(id: "msg_trans", section: .messages, title: "Прозрачные сообщения", keywords: ["прозрачные", "сообщения"]),
        // Голосовые
        FgramSearchableItem(id: "voice_mic", section: .voice, title: "Встроенный микрофон устройства", keywords: ["микрофон", "голосовые"]),
        FgramSearchableItem(id: "voice_no_next", section: .voice, title: "Не прослушивать следующее голосовое", keywords: ["следующее", "голосовые"]),
        FgramSearchableItem(id: "voice_ttl", section: .voice, title: "Запись сразу одноразовых голосовых", keywords: ["одноразовые", "голосовые"]),
        FgramSearchableItem(id: "voice_speech", section: .voice, title: "Транскрибировать через Apple Speech", keywords: ["транскрибация", "speech", "apple"]),
        // Плагины
        FgramSearchableItem(id: "plugins_catalog", section: .plugins, title: "Каталог и движок плагинов (JavaScriptCore)", keywords: ["плагины", "каталог", "js"])
    ]

    public static func search(_ query: String) -> [FgramSearchableItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return allItems }
        return allItems.filter { item in
            if item.title.lowercased().contains(trimmed) { return true }
            return item.keywords.contains(where: { $0.lowercased().contains(trimmed) })
        }
    }
}

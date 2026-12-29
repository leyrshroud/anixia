import Foundation

public enum AnixError: Error, LocalizedError, Equatable, Sendable {
    case unauthorized
    case invalidURL(String)
    case httpError(statusCode: Int, message: String)
    case apiError(code: Int, path: String, message: String)
    case decodingError(String)
    /// `code` is an `NSURLErrorDomain` code when the system gave one.
    case networkError(String, code: Int? = nil)
    case resolverError(String)

    public var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Требуется вход в аккаунт"
        case .invalidURL(let raw):
            return "Некорректный адрес: \(raw)"
        case .httpError(let statusCode, let message):
            return "Ошибка сервера (\(statusCode)): \(message)"
        case .apiError(let code, _, let message):
            return message.isEmpty ? "Ошибка API (код \(code))" : message
        case .decodingError(let details):
            return "Ошибка разбора ответа: \(details)"
        case .networkError(let details, _):
            return "Ошибка сети: \(details)"
        case .resolverError(let details):
            return details
        }
    }

    /// The server knows no such title: it was deleted or hidden.
    public var isReleaseNotFound: Bool {
        guard case .apiError(let code, let path, _) = self else { return false }
        return code == 2 && Self.isReleasePage(path)
    }

    private static func isReleasePage(_ path: String) -> Bool {
        path.range(of: #"^/release/\d+$"#, options: .regularExpression) != nil
    }

    public static func message(forCode code: Int, path: String) -> String {
        if isReleasePage(path) {
            if code == 2 { return "Тайтл не найден. Возможно, он был удалён и больше недоступен" }
        } else if path.contains("/auth/signIn") {
            switch code {
            case 2: return "Неверный логин"
            case 3: return "Неверный пароль"
            default: break
            }
        } else if path.contains("/auth/signUp") {
            switch code {
            case 2: return "Некорректный логин"
            case 3: return "Некорректная почта"
            case 4: return "Некорректный пароль"
            case 5: return "Логин уже занят"
            case 6: return "Эта почта уже используется"
            case 7: return "Код уже отправлен"
            case 8: return "Не удалось отправить код"
            case 9: return "Этот почтовый сервис не поддерживается"
            case 10: return "Слишком много регистраций, попробуйте позже"
            default: break
            }
        } else if path.contains("/auth/verify") {
            switch code {
            case 2: return "Некорректный логин"
            case 3: return "Некорректная почта"
            case 4: return "Некорректный пароль"
            case 5: return "Логин уже занят"
            case 6: return "Эта почта уже используется"
            case 7: return "Неверный код подтверждения"
            case 8: return "Срок действия кода истёк"
            case 9: return "Сессия подтверждения недействительна"
            default: break
            }
        } else if path.contains("/auth/restore/verify") {
            switch code {
            case 2: return "Профиль не найден"
            case 3: return "Новый пароль не подходит"
            case 4: return "Неверный код подтверждения"
            case 5: return "Срок действия кода истёк"
            case 6: return "Сессия восстановления недействительна"
            default: break
            }
        } else if path.contains("/auth/restore") {
            switch code {
            case 2: return "Профиль не найден"
            case 3: return "Код уже отправлен"
            case 4: return "Не удалось отправить код"
            default: break
            }
        } else if path.contains("/profile/friend/request/send") {
            switch code {
            case 4: return "Вы заблокировали этого пользователя"
            case 5: return "Пользователь заблокировал вас"
            case 6: return "Достигнут лимит друзей"
            case 7: return "У пользователя достигнут лимит друзей"
            case 8: return "Пользователь ограничил входящие заявки в друзья"
            case 9: return "Достигнут лимит исходящих заявок"
            default: break
            }
        } else if path.contains("/profile/preference/login/change") {
            switch code {
            case 2: return "Некорректный никнейм (от 3 до 20 символов)"
            case 3: return "Этот никнейм уже занят"
            case 4: return "Слишком рано для повторной смены никнейма"
            default: break
            }
        } else if path.contains("/profile/preference/email/change") {
            switch code {
            case 2: return "Неверный текущий пароль"
            case 3: return "Неверная текущая почта"
            case 4: return "Некорректный новый email"
            case 5: return "Эта почта уже используется"
            case 6: return "Код уже отправлен, подождите немного"
            case 7: return "Не удалось отправить код на эту почту"
            default: break
            }
        } else if path.contains("/profile/preference/email/resend") {
            switch code {
            case 2: return "Неверный текущий пароль"
            case 3: return "Неверная текущая почта"
            case 4: return "Сессия смены почты устарела"
            case 5: return "Не удалось отправить код"
            default: break
            }
        } else if path.contains("/profile/preference/email/verify") {
            switch code {
            case 2: return "Некорректный email"
            case 3: return "Неверный код подтверждения"
            case 4: return "Срок действия кода истёк"
            case 5: return "Сессия смены почты устарела"
            case 6: return "Эта почта уже используется"
            default: break
            }
        } else if path.contains("/profile/preference/password/change") {
            switch code {
            case 2: return "Новый пароль не подходит (минимум 6 символов)"
            case 3: return "Неверный текущий пароль"
            default: break
            }
        } else if path.contains("/channel/blog/create") {
            if code == 2 {
                return "Недостаточный уровень репутации для создания блога"
            }
        } else if path.contains("/profile/preference/badge/showcase") {
            switch code {
            case 2: return "Этот значок нельзя закрепить"
            case 3: return "На витрине можно закрепить не более 3 значков"
            default: break
            }
        } else if path.contains("/profile/preference/badge/edit") && code == 2 {
            return "Значок не найден"
        } else if path.contains("/profile/preference/notification/") && code == 2 {
            return "Не удалось сохранить настройки уведомлений"
        } else if path.contains("/export/bookmarks") {
            switch code {
            case 2: return "Выберите хотя бы один список"
            case 3: return "Некорректные параметры экспорта"
            default: break
            }
        } else if path.contains("/profile/") && code == 2 {
            return "Профиль не найден"
        } else if path.contains("/channel/create") || path.contains("/channel/edit/") {
            switch code {
            case 2: return "Название канала — от 5 до 60 символов"
            case 3: return "Описание канала — не больше 1000 символов"
            case 4: return "Вы превысили допустимый еженедельный лимит по созданию каналов"
            case 5: return "Канал не найден"
            case 6: return "Нет прав на управление этим каналом"
            case 7: return "Создатель канала заблокирован"
            default: break
            }
        } else if path.contains("/channel/delete/")
            || path.contains("/channel/avatar/upload/")
            || path.contains("/channel/cover/upload/")
            || path.contains("/channel/cover/delete/") {
            switch code {
            case 2: return "Канал не найден"
            case 3: return "Нет прав на управление этим каналом"
            default: break
            }
        } else if path.contains("/editor/available") {
            switch code {
            case 2: return "Редактор временно недоступен"
            case 3: return "Вы превысили дневной лимит публикаций"
            case 4: return "Канал не найден"
            case 5: return "Нет прав на публикацию в этом канале"
            case 6: return "Создатель канала заблокирован"
            case 7: return "Для этого действия необходимо создать блог в профиле"
            default: break
            }
        } else if path.contains("/permission/manage") {
            switch code {
            case 2: return "Некорректный уровень прав"
            case 3: return "Пользователь не является подписчиком канала"
            case 4: return "Канал не найден"
            case 5: return "Нет прав на управление этим каналом"
            default: break
            }
        } else if path.contains("/article/create/")
            || path.contains("/article/edit/")
            || path.contains("/article/suggestion/create/")
            || path.contains("/article/suggestion/publish/") {
            switch code {
            case 3: return "Некорректное содержимое записи"
            case 5: return "Публикация временно недоступна"
            case 6: return "Превышен дневной лимит записей"
            case 7: return "Канал не найден"
            case 8: return "Нет прав для этого действия"
            case 9: return "Создатель канала заблокирован"
            case 10: return "Вы заблокированы в этом канале"
            case 13: return "Для предложения записей необходимо создать блог в профиле"
            default: break
            }
        }

        switch code {
        case 1: return "Внутренняя ошибка сервера"
        case 401: return "Требуется вход в аккаунт"
        case 402: return "Аккаунт заблокирован"
        case 403: return "Доступ запрещён"
        default: return "Ошибка API (код \(code))"
        }
    }
}

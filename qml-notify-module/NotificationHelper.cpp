/*
 * Copyright (C) 2016 Canonical Ltd.
 *
 * Contact: Alberto Mardegan <alberto.mardegan@canonical.com>
 *
 * This file is part of account-polld
 *
 * This program is free software: you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 3, as published
 * by the Free Software Foundation.
 *
 * This program is distributed in the hope that it will be useful, but
 * WITHOUT ANY WARRANTY; without even the implied warranties of
 * MERCHANTABILITY, SATISFACTORY QUALITY, or FITNESS FOR A PARTICULAR
 * PURPOSE.  See the GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program.  If not, see <http://www.gnu.org/licenses/>.
 */


#include "NotificationHelper.h"
#include <QDebug>
#include <QByteArray>
#include <QDBusMessage>
#include <QJsonDocument>
#include <QJsonArray>
#include <QCoreApplication>

#define PUSH_SERVICE "com.lomiri.PushNotifications"
#define POSTAL_SERVICE "com.lomiri.Postal"
#define PUSH_PATH "/com/lomiri/PushNotifications"
#define POSTAL_PATH "/com/lomiri/Postal"
#define PUSH_IFACE "com.lomiri.PushNotifications"
#define POSTAL_IFACE "com.lomiri.Postal"



QJsonObject NotificationHelper::buildSummaryMessage(const QString &title,const QString &message) {


    QString appid=push_app_id.section('_', 0, 0);
    QString activityid=push_app_id.section('_', 1, 1);
    // Use dynamic path from app directory instead of hardcoded path
    QString appDir = QCoreApplication::applicationDirPath();
    QString icon = appDir + QString("/icon.png");

    QJsonObject c;
    c["summary"] = title;
    if (message.length()>0)
        c["body"] = message;
    c["popup"] = true;
    c["persist"] = true;
    c["icon"] = icon;
    QJsonArray actions = QJsonArray();
    QString actionUri = QStringLiteral("appid://")+appid+"/"+activityid+"/current-user-version";
    actions.append(actionUri);
    c["actions"] = actions;

    QJsonObject notification;
    notification["card"] = c;
    notification["sound"] = true;
    notification["vibrate"] = true;
    QJsonObject res;
    res["notification"] = notification;
    return res;
}


bool NotificationHelper::sendJSON(const QJsonObject &message)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(POSTAL_SERVICE,
                                                      makePath(push_app_id),
                                                      POSTAL_IFACE,
                                                      "Post");
    msg << push_app_id;
    QByteArray data = QJsonDocument(message).toJson(QJsonDocument::Compact);
    msg << QString::fromUtf8(data);

    qDebug() << "[POST] >>  " << msg;

    QDBusMessage reply = m_conn.call(msg);
    if (reply.type() == QDBusMessage::ErrorMessage) {
        qDebug() << "[POST ERROR] " << reply.errorMessage();
        return false;
    }
    qDebug() << "[POST SUCCESS] >> Message posted.";
    QJsonObject n = message.value("notification").toObject();
    QString tag = n.value("tag").toString();
    return true;
}



bool NotificationHelper::updateCount(const int count)
{
    bool visible = count != 0;
    QDBusMessage message = QDBusMessage::createMethodCall(POSTAL_SERVICE,
                                                          makePath(push_app_id),
                                                          POSTAL_IFACE,
                                                          "SetCounter");
    message << push_app_id << count << visible;
    bool result = m_conn.send(message);
    if (result) {
        qDebug() << "[COUNT] >> Updated.";
    }
    return result;
    
}

QString NotificationHelper::get_push_token()
{
    // Register with modern Lomiri push service using app-scoped DBus path required by AppArmor
    QDBusMessage msg = QDBusMessage::createMethodCall(
        PUSH_SERVICE,
        QString::fromUtf8(makePath(push_app_id, "/com/lomiri/PushNotifications/")),
        PUSH_IFACE,
        "Register"
    );
    msg << push_app_id;
    QDBusMessage reply = m_conn.call(msg);
    if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()) {
        QString token = reply.arguments().first().toString();
        qDebug() << "[PUSH TOKEN] Registered with Lomiri Push Service:" << token;
        return token;
    }

    // Fallback to legacy Ubuntu push service
    QDBusMessage legacyMsg = QDBusMessage::createMethodCall(
        "com.ubuntu.PushNotifications",
        QString::fromUtf8(makePath(push_app_id, "/com/ubuntu/PushNotifications/")),
        "com.ubuntu.PushNotifications",
        "Register"
    );
    legacyMsg << push_app_id;
    QDBusMessage legacyReply = m_conn.call(legacyMsg);
    if (legacyReply.type() == QDBusMessage::ReplyMessage && !legacyReply.arguments().isEmpty()) {
        QString token = legacyReply.arguments().first().toString();
        qDebug() << "[PUSH TOKEN] Registered with Ubuntu Push Service:" << token;
        return token;
    }

    qDebug() << "[PUSH TOKEN] Could not register push token via DBus:" << reply.errorMessage();
    return QString();
}

QByteArray NotificationHelper::makePath(const QString &appId, const char *basePrefix)
{
    QByteArray path(basePrefix ? basePrefix : "/com/lomiri/Postal/");

    QByteArray pkg = appId.split('_').first().toUtf8();
    for (int i = 0; i < pkg.count(); i++) {
        char buffer[10];
        char c = pkg[i];
        switch (c) {
        case '+':
        case '.':
        case '-':
        case ':':
        case '~':
        case '_':
            sprintf(buffer, "_%.2x", c);
            path += buffer;
            break;
        default:
            path += c;
        }
    }
    qDebug() << "[PATH] >> " << path;
    return path;
}

NotificationHelper::NotificationHelper(QObject *parent) : QObject(parent),
    m_conn(QDBusConnection::sessionBus())
{

}


void NotificationHelper::showNotificationMessage(const QString &title,const QString &message)
{
    sendJSON(buildSummaryMessage(title,message));
}

QString NotificationHelper::get_push_app_id() 
{ return push_app_id; }
   
void NotificationHelper::set_push_app_id(QString value)
{ push_app_id = value; }

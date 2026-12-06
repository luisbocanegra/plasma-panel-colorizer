/*
    SPDX-FileCopyrightText: %{CURRENT_YEAR} %{AUTHOR} <%{EMAIL}>
    SPDX-License-Identifier: LGPL-2.1-or-later
*/
// panelspacerplugin.cpp

#include "panelcolorizer.h"
#include <QBitmap>
#include <QDebug>
#include <QIcon>
#include <QObject>
#include <QPainter>
#include <QPainterPath>
#include <QPixmap>
#include <QRegion>

PanelColorizer::PanelColorizer(QObject *parent) : QObject(parent) {}

void PanelColorizer::updatePanelMask(int index, QRectF rect, double topLeftRadius, double topRightRadius,
                                     double bottomLeftRadius, double bottomRightRadius, QPointF offset,
                                     int radiusCompensation, bool visible) {
    if (rect.isEmpty()) {
        qWarning() << "PanelColorizer::updatePanelMask: Invalid rect: " << rect;
        return;
    }

    QPixmap pixmap(rect.size().toSize());
    // The QPA screen can disappear while Plasma starts or shuts down.
    if (pixmap.isNull()) {
        return;
    }
    pixmap.fill(Qt::transparent);
    // Draw the QPainterPath onto the QPixmap for antialiasing
    QPainter painter(&pixmap);
    if (!painter.isActive()) {
        qWarning() << "PanelColorizer::updatePanelMask: QPainter is not active";
        return;
    }
    painter.setRenderHint(QPainter::Antialiasing);
    painter.setBrush(Qt::black);
    // no border
    painter.setPen(Qt::NoPen);

    // HACK: make the kornes less visible
    topLeftRadius += (topLeftRadius != 0) ? radiusCompensation : 0;
    topRightRadius += (topRightRadius != 0) ? radiusCompensation : 0;
    bottomLeftRadius += (bottomLeftRadius != 0) ? radiusCompensation : 0;
    bottomRightRadius += (bottomRightRadius != 0) ? radiusCompensation : 0;
    QPainterPath path;
    path.moveTo(rect.topLeft() + QPointF(topLeftRadius, 0));
    path.lineTo(rect.topRight() - QPointF(topRightRadius, 0));
    path.quadTo(rect.topRight(), rect.topRight() + QPointF(0, topRightRadius));
    path.lineTo(rect.bottomRight() - QPointF(0, bottomRightRadius));
    path.quadTo(rect.bottomRight(), rect.bottomRight() - QPointF(bottomRightRadius, 0));
    path.lineTo(rect.bottomLeft() + QPointF(bottomLeftRadius, 0));
    path.quadTo(rect.bottomLeft(), rect.bottomLeft() - QPointF(0, bottomLeftRadius));
    path.lineTo(rect.topLeft() + QPointF(0, topLeftRadius));
    path.quadTo(rect.topLeft(), rect.topLeft() + QPointF(topLeftRadius, 0));

    painter.drawPath(path);

    QRegion region = QRegion(pixmap.createMaskFromColor(Qt::transparent));
    double translateX = abs(offset.x());
    double translateY = abs(offset.y());
    region.translate(translateX, translateY);

    m_regions[index] = qMakePair(region, visible);
    combineRegions();
}

QVariant PanelColorizer::mask() const { return QVariant::fromValue(m_mask); }

void PanelColorizer::combineRegions() {
    QRegion combined;
    for (const auto &pair : m_regions) {
        if (pair.second) {
            combined = combined.united(pair.first);
        }
    }

    bool hadRegions = hasRegions();
    if (m_mask != combined) {
        m_mask = combined;
        emit maskChanged();
    }

    if (hadRegions != hasRegions()) {
        emit hasRegionsChanged();
    }
}

bool PanelColorizer::hasRegions() const { return !m_mask.isEmpty(); }

void PanelColorizer::removeMaskRegion(int index) {
    if (m_regions.remove(index) > 0) {
        combineRegions();
    }
}

QString PanelColorizer::getIconHash(const QVariant &variant) {

    QString hashString;

    if (!variant.canConvert<QIcon>()) {
        qWarning() << variant << "is not a QIcon";
        return hashString;
    }
    QIcon icon = qvariant_cast<QIcon>(variant);

    if (icon.isNull()) {
        qWarning() << "icon is empty";
        return hashString;
    }

    QList<QSize> sizes = icon.availableSizes(QIcon::Normal, QIcon::Off);

    if (sizes.empty()) {
        qWarning() << "icon doesn't have any icon size";
        return hashString;
    }

    QImage img = icon.pixmap(sizes.first(), QIcon::Normal, QIcon::Off).toImage().convertToFormat(QImage::Format_ARGB32);

    QByteArray ba(reinterpret_cast<const char *>(img.bits()), img.sizeInBytes());
    QByteArray hash = QCryptographicHash::hash(ba, QCryptographicHash::Sha1);
    hashString = QString::fromUtf8(hash.toHex());
    return hashString;
}

void PanelColorizer::setScreenEdgeMargin(QWindow *window, int margin) {
    if (!window) {
        qWarning() << "PanelColorizer::setScreenEdgeMargin: null window";
        return;
    }

    if (!m_layerWindow && !(m_layerWindow = LayerShellQt::Window::get(window))) {
        qWarning() << "PanelColorizer::setScreenEdgeMargin: " << window << " has no layer-shell window";
        return;
    }

    if (margin < 0) {
        qWarning() << "PanelColorizer::setScreenEdgeMargin: negative value is not allowed";
        return;
    }

    m_margin = margin;

    if (!m_panelWindow) {
        m_panelWindow = window;

        m_panelPositionOffset = QPoint();

        connect(m_layerWindow, &LayerShellQt::Window::marginsChanged, this, &PanelColorizer::setMargins);
        connect(m_layerWindow, &LayerShellQt::Window::anchorsChanged, this, &PanelColorizer::setMargins);

        // panel positions popups relative to the window position so we need to update that too
        connect(m_panelWindow, &QWindow::xChanged, this, &PanelColorizer::setPosition);
        connect(m_panelWindow, &QWindow::yChanged, this, &PanelColorizer::setPosition);
    }

    setMargins();
    syncPanelPosition(false);
}

void PanelColorizer::syncPanelPosition(bool positionSetByPlasma) {
    const QPoint wanted(m_layerMargins.left() - m_layerMargins.right(), m_layerMargins.top() - m_layerMargins.bottom());
    QPoint base = m_panelWindow->position();
    if (!positionSetByPlasma) {
        base -= m_panelPositionOffset;
    }
    m_panelPositionOffset = wanted;
    m_panelPosition = base + wanted;
    if (m_panelPosition != m_panelWindow->position()) {
        m_syncingPosition = true;
        m_panelWindow->setPosition(m_panelPosition);
        m_syncingPosition = false;
    }
}

void PanelColorizer::clearScreenEdgeMargin() {
    if (!m_panelWindow) {
        return;
    }
    m_margin = 0;
    if (m_layerWindow) {
        m_layerWindow->disconnect(this);
        setMargins();
    }
    if (m_panelWindow) {
        m_panelWindow->disconnect(this);
        syncPanelPosition(false);
    }

    m_panelWindow = nullptr;
    m_layerWindow = nullptr;
}

void PanelColorizer::setMargins() {
    // setPosition() makes Plasma re-run updateLayerWindow()
    // setting margins during that window can cause a crash
    if (m_syncingPosition) {
        return;
    }
    m_layerMargins = QMargins();
    switch (m_layerWindow->exclusiveEdge()) {
    case LayerShellQt::Window::AnchorTop:
        m_layerMargins.setTop(m_margin);
        break;
    case LayerShellQt::Window::AnchorBottom:
        m_layerMargins.setBottom(m_margin);
        break;
    case LayerShellQt::Window::AnchorLeft:
        m_layerMargins.setLeft(m_margin);
        break;
    case LayerShellQt::Window::AnchorRight:
        m_layerMargins.setRight(m_margin);
        break;
    default:
        break;
    }
    if (m_layerWindow->margins() != m_layerMargins) {
        m_layerWindow->setMargins(m_layerMargins);
    }
}

void PanelColorizer::setPosition() {
    if (m_syncingPosition || m_panelWindow->position() == m_panelPosition) {
        return;
    }
    syncPanelPosition(true);
}

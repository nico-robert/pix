# 19-Dec-2026 : v1.0 : Initial example

lappend auto_path [file dirname [file dirname [file dirname [info script]]]]

package require pix

proc glow {ctx path color radius {spread 0} {lineWidth 0}} {
    set dev [pix::path::copy $path]
    pix::path::transform $dev [pix::ctx::getTransform $ctx]
    set b [pix::path::computeBounds $dev]

    set pad [expr {int(ceil($radius * 3 + $spread + $lineWidth))}]
    set x0  [expr {int(floor([dict get $b x])) - $pad}]
    set y0  [expr {int(floor([dict get $b y])) - $pad}]
    set w   [expr {int(ceil([dict get $b w])) + 2 * $pad}]
    set h   [expr {int(ceil([dict get $b h])) + 2 * $pad}]

    pix::path::transform $dev [pix::mtx::trans [list [expr {-$x0}] [expr {-$y0}]]]

    set layer [pix::ctx::new [list $w $h]]
    if {$lineWidth > 0} {
        pix::ctx::lineWidth $layer $lineWidth
        pix::ctx::strokeStyle $layer $color
        pix::ctx::stroke $layer $dev
    } else {
        pix::ctx::fillStyle $layer $color
        pix::ctx::fill $layer $dev
    }

    # 'shadow' returns a new image.
    set shadow [pix::img::shadow [pix::ctx::getImage $layer] \
    [list offset {0 0} spread $spread blur $radius color $color]]

    pix::ctx::save $ctx
    pix::ctx::resetTransform $ctx
    pix::ctx::drawImage $ctx $shadow [list $x0 $y0]
    pix::ctx::restore $ctx

    pix::img::destroy $shadow
    pix::ctx::destroy $layer
    pix::path::destroy $dev
}

set ctx [pix::ctx::new {200 200} "#0a0a14"]

# Filled shape.
set circle [pix::path::new]
pix::path::circle $circle {100 55} 28

glow $ctx $circle "#FFC800" 12 3
pix::ctx::fillStyle $ctx "#FFF3B0"
pix::ctx::fill $ctx $circle

# Stroked shape.
set box [pix::path::new]
pix::path::roundedRect $box {40 115} {120 55} 12

glow $ctx $box "#00C8FF" 8 2 4
pix::ctx::lineWidth $ctx 4
pix::ctx::strokeStyle $ctx "#C8F4FF"
pix::ctx::stroke $ctx $box

set p [image create photo]
pix::drawSurface $ctx $p

label .l1 -image $p -borderwidth 0
pack .l1 -fill both -expand 1
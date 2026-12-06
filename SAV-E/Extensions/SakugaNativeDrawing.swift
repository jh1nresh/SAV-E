/*
MIT License

Copyright (c) 2026 Justin Finkelman

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/
#if SAVVY_MAIN_APP
import UIKit
import SwiftUI

// Native port of Sakuga core.js, button.js, input.js and progress.js at
// c3dabb173928a3ad2372183103caf2e6f50953d0. Equations and geometry are upstream;
// palette, native control bindings and indeterminate loading are Savvy adapters.
struct SakugaSpring {
    var x: Double
    var v = 0.0
    var target: Double
    let stiffness: Double
    let damping: Double
    init(_ x: Double, _ stiffness: Double, _ damping: Double) {
        self.x = x; target = x; self.stiffness = stiffness; self.damping = damping
    }
    mutating func step(_ dt: Double) -> Double {
        guard dt > 0 else { return x }
        let n = Int(ceil(dt / 0.008)), h = dt / Double(n)
        for _ in 0..<n { v += (-stiffness * (x - target) - damping * v) * h; x += v * h }
        return x
    }
    var settled: Bool { abs(x - target) < 0.001 && abs(v) < 0.01 }
}

enum SakugaMath {
    static func clamp(_ n: Double) -> Double { min(1, max(0, n)) }
    static func out(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    static func inside(_ t: Double) -> Double { t * t * t }
    static func back(_ t: Double) -> Double { 1 + 2.70158 * pow(t - 1, 3) + 1.70158 * pow(t - 1, 2) }
    static func random(_ a: Double, _ b: Double) -> Double { Double.random(in: a...b) }
}

struct SakugaPaint {
    let fill: CGColor, shade: CGColor, line: CGColor, accent: CGColor, ink: CGColor
    init(traits: UITraitCollection) {
        func color(_ c: Color) -> CGColor { UIColor(c).resolvedColor(with: traits).cgColor }
        fill = color(SaveBrandUI.surface); shade = color(SaveBrandUI.brand)
        line = color(SaveBrandUI.ink); accent = color(SaveBrandUI.accent); ink = color(SaveBrandUI.ink)
    }
    func blob(_ g: CGContext, _ circles: [(Double, Double, Double)], width: Double = 1.5,
              lightX: Double = -1, arcs: Bool = false, depth: Double = 1) {
        let path = CGMutablePath()
        for (x, y, r) in circles where r > 0.3 { path.addEllipse(in: CGRect(x: x-r, y: y-r, width: r*2, height: r*2)) }
        g.saveGState(); g.addPath(path); g.setStrokeColor(line); g.setLineWidth(width*2); g.strokePath(); g.restoreGState()
        g.saveGState(); g.addPath(path); g.clip(); g.setFillColor(shade); g.fill(CGRect(x: -10000, y: -10000, width: 20000, height: 20000))
        let r = circles.first?.2 ?? 8
        g.saveGState(); g.translateBy(x: lightX*r*0.2*depth, y: -r*0.26*depth)
        g.addPath(path); g.setFillColor(fill); g.fillPath(); g.restoreGState()
        if arcs {
            g.setStrokeColor(line); g.setLineWidth(width*0.75)
            for (x, y, r) in circles where r > 3 {
                g.move(to: CGPoint(x: x+cos(-2.7)*r, y: y+sin(-2.7)*r))
                g.addArc(center: CGPoint(x:x,y:y), radius:r, startAngle:-2.7, endAngle:-0.5, clockwise:false)
            }
            g.strokePath()
        }
        g.restoreGState()
    }
    func shape(_ g: CGContext, _ path: CGPath, width: Double = 1.5, offset: Double = 3) {
        g.saveGState(); g.addPath(path); g.setStrokeColor(line); g.setLineWidth(width*2); g.strokePath(); g.restoreGState()
        g.saveGState(); g.addPath(path); g.clip(); g.setFillColor(shade); g.fill(CGRect(x:-10000,y:-10000,width:20000,height:20000))
        g.translateBy(x:-offset*0.7,y:-offset); g.addPath(path); g.setFillColor(fill); g.fillPath(); g.restoreGState()
    }
}

/// One finite particle queue. Random choices are made at spawn, never at paint.
/// Bounded to 160 live effects; a new click cancels that control's old sequence.
@MainActor final class SakugaParticles {
    struct Effect {
        let owner: UUID, start: Double, life: Double
        let paint: (CGContext, SakugaPaint, Double, Double) -> Void
    }
    private var items: [Effect] = []
    private(set) var time = 0.0
    var isEmpty: Bool { items.isEmpty }
    func clear(owner: UUID? = nil) { if let owner { items.removeAll { $0.owner == owner } } else { items.removeAll() } }
    func step(_ dt: Double) { time += min(max(dt,0),0.034); items.removeAll { time >= $0.start+$0.life } }
    func draw(_ g: CGContext, paint: SakugaPaint) {
        for e in items where time >= e.start {
            let t=time-e.start
            g.saveGState(); e.paint(g,paint,t/e.life,t); g.restoreGState()
        }
    }
    private func add(_ owner: UUID, life: Double, delay: Double = 0,
                     _ paint: @escaping (CGContext,SakugaPaint,Double,Double)->Void) {
        if items.count >= 160 { items.removeFirst() }
        items.append(Effect(owner:owner,start:time+delay,life:life,paint:paint))
    }
    func puff(_ owner: UUID, x: Double, y: Double, size: Double = 13, n: Int = 5,
              vx: Double = 0, vy: Double = -18, life: Double = 0.8, delay: Double = 0) {
        var lobes=(0..<n).map { i in (Double(i)/Double(n)*2*Double.pi+SakugaMath.random(0,0.6), SakugaMath.random(0.25,0.9)*size, SakugaMath.random(0.55,1)*size, SakugaMath.random(0,2 * .pi), SakugaMath.random(0.6,1.3)) }
        lobes.insert((0,0,size,0,1),at:0)
        let frozen=lobes
        add(owner,life:life,delay:delay) { g,p,k,t in
            let grow=SakugaMath.back(SakugaMath.clamp(t/0.22)), die=1-SakugaMath.inside(SakugaMath.clamp((k-0.55)/0.45))
            let ease=SakugaMath.out(k), px=x+vx*ease*life, py=y+vy*ease*life
            let circles=frozen.map { a,d,r,phase,speed in
                (px+cos(a+t*0.9*speed)*d*(0.5+ease*0.9), py+sin(a+t*0.9*speed)*d*(0.5+ease*0.9)-ease*5*speed, r*grow*die*(1+sin(t*9+phase)*0.05))
            }
            p.blob(g,circles,lightX:0.5,arcs:size>6.5,depth:1.5)
        }
    }
    func lines(_ owner:UUID,x:Double,y:Double,n:Int = 1,direction:Double = .pi,length:Double = 46,spread:Double = 3,life:Double = 0.3) {
        for _ in 0..<n {
            let o=SakugaMath.random(-spread,spread),l=length*SakugaMath.random(0.5,1.3),d=SakugaMath.random(0,0.25),w=SakugaMath.random(1,2.6)
            add(owner,life:life) {g,p,k,_ in
                let kk=SakugaMath.clamp((k-d)/(1-d)),a=SakugaMath.out(kk),b=SakugaMath.inside(kk),px=x-sin(direction)*o,py=y+cos(direction)*o
                guard kk>0 else{return};g.setStrokeColor(p.line);g.setLineWidth(w*(1-b))
                g.move(to:CGPoint(x:px+cos(direction)*l*b*1.4,y:py+sin(direction)*l*b*1.4))
                g.addLine(to:CGPoint(x:px+cos(direction)*l*(0.2+a*1.2),y:py+sin(direction)*l*(0.2+a*1.2)));g.strokePath()
            }
        }
    }
    func lettering(_ owner:UUID,name:String,x:Double,y:Double,size:Double,life:Double,rotation:Double = -0.12) {
        guard let word=SakugaLettering.words[name] else{return}
        var spring=SakugaSpring(0.2,520,17);spring.target=1
        var last=0.0
        add(owner,life:life) {g,p,k,t in
            let sc=spring.step(t-last)*(1-SakugaMath.inside(SakugaMath.clamp((k-0.86)/0.14)))*size/word.width;last=t
            g.translateBy(x:x+sin(t*31)*0.8,y:y+cos(t*27)*0.8);g.rotate(by:rotation+sin(t*6)*0.03)
            g.scaleBy(x:sc,y:sc);g.translateBy(x:-word.width/2,y:-word.height/2)
            g.setLineJoin(.round);g.addPath(word.path);g.setStrokeColor(p.fill);g.setLineWidth(word.width*0.07);g.strokePath()
            g.addPath(word.path);g.setFillColor(p.ink);g.fillPath()
        }
    }
}

@MainActor private enum SakugaLettering {
    struct Word { let width: Double; let height: Double; let path: CGPath }
    static let words: [String:Word] = [
        "gogo": Word(width:520,height:288,path:parse("M1 284C1 281 1 274 1 268L2 257L15 253C22 250 32 247 37 246C42 245 46 244 46 243C47 243 50 217 49 216C48 215 31 222 19 228C4 235 6 235 6 231C7 229 7 229 6 229C4 230 4 231 6 220C8 215 9 208 10 206C10 202 10 201 13 201C15 200 24 197 34 194C43 190 51 187 52 187C52 187 52 189 52 192C52 198 53 199 60 196C66 193 79 190 80 190C80 191 79 198 77 207C73 225 70 242 70 254C69 263 72 261 44 270C28 275 18 279 1 288C0 288 0 286 1 284ZM84 281C84 280 85 273 87 263C88 254 89 245 89 243L88 239L102 234C109 232 122 228 129 226C136 224 143 222 143 222C143 221 149 189 149 187C149 185 148 186 133 192C119 197 105 204 97 209L93 211L93 207C94 203 94 202 93 203C91 203 91 202 93 198C98 186 102 173 102 169C102 167 103 166 103 166C109 164 125 159 137 154C145 151 151 149 152 149C152 149 153 152 154 156C154 160 154 163 155 163C155 163 159 161 164 159C171 156 190 152 191 153C191 153 189 164 185 178C179 205 174 231 174 240L174 245L163 248C157 250 148 253 142 255C131 258 101 271 90 278C85 281 84 281 84 281ZM191 269C191 268 192 260 193 251C195 241 196 230 196 225L196 217L200 216C203 215 217 211 233 206C249 200 263 196 265 196C267 195 268 194 269 194C269 193 276 149 276 148C275 147 241 160 230 166C226 168 219 172 214 175C201 182 202 183 205 165C206 159 208 147 209 140L211 126L215 125C217 125 231 121 247 116C263 110 276 106 278 106C280 105 280 105 281 114C281 122 281 123 283 123C284 122 289 120 294 118C307 113 327 109 327 112C327 113 324 125 321 139C312 173 305 212 307 219L307 223L298 226C293 228 283 231 276 232C259 237 209 259 196 267C192 269 192 269 191 269ZM321 255C321 253 333 202 333 201C334 201 333 199 332 197C330 192 331 191 338 191C342 190 357 187 372 184C387 180 404 176 410 175C415 174 420 173 420 172C421 172 433 117 433 115C433 113 430 114 418 118C396 124 369 136 353 146C348 150 344 152 343 152C343 151 343 148 344 144C346 137 346 136 343 138C340 139 340 139 344 124C349 108 352 94 352 88C352 83 353 81 356 81C359 81 381 75 402 69C421 63 436 59 437 59C437 60 437 65 438 70C438 76 439 81 439 82C440 82 446 80 454 77C466 72 469 72 481 70C500 68 498 68 496 73C496 76 493 84 491 92C489 99 485 112 483 119C478 132 470 167 469 178C468 182 467 187 466 191C465 195 465 200 465 203L464 209L455 211C450 212 441 215 435 216C429 218 420 221 415 223C395 228 372 237 353 246C332 257 332 257 332 254C333 251 331 251 326 254C322 257 321 258 321 255ZM55 179L56 164L64 160C69 158 74 156 74 157C74 157 73 164 71 173L67 188L62 191C59 193 56 194 56 194C55 194 55 187 55 179ZM72 188C72 186 78 162 79 161C80 160 93 155 94 155C95 155 93 162 89 173L85 184L79 186C73 188 72 188 72 188ZM157 140C157 130 157 121 156 119C156 116 156 115 159 115C160 114 166 112 171 109C176 107 181 105 181 106C182 106 181 111 179 116C178 122 176 132 175 138C174 145 173 151 173 151C172 151 158 158 158 158C157 158 157 150 157 140ZM178 149C178 146 185 115 186 114C187 113 202 107 204 107C206 107 205 113 199 131L195 146L188 148C184 149 180 150 179 150C179 150 178 150 178 149ZM285 103C285 95 285 84 285 78C285 67 285 67 288 66C293 65 300 63 308 59C320 54 319 54 315 69C311 81 308 93 306 102C305 108 305 109 302 109C301 110 296 112 292 114C288 115 285 117 285 117C284 117 284 111 285 103ZM311 106C311 105 313 97 316 87C318 77 320 68 321 67C321 66 322 65 323 64C325 63 345 56 346 56C348 56 347 62 341 78C332 104 334 102 323 105C318 106 313 107 312 108C312 108 311 107 311 106ZM443 74C442 73 442 15 442 14C443 14 445 13 447 13C450 13 458 10 466 6C474 3 481 0 481 1C482 1 480 10 478 20C475 30 472 45 470 52C469 60 467 66 467 66C466 66 461 68 455 71C442 76 443 75 443 74ZM475 64C475 64 478 52 481 37L487 11L503 5C512 2 519 0 519 1C521 2 505 55 502 59C502 59 497 61 490 62C484 63 478 64 477 65C476 65 475 65 475 64Z")),
    ]
    // Upstream traced art contains only absolute M/L/C/Z operations.
    private static func parse(_ svg: String) -> CGPath {
        let pattern = try! NSRegularExpression(pattern: "[MCLZ]|-?[0-9]+(?:\\.[0-9]+)?")
        let ns=svg as NSString
        let tokens=pattern.matches(in:svg,range:NSRange(location:0,length:ns.length)).map { ns.substring(with:$0.range) }
        var index=0
        func point()->CGPoint { let x=Double(tokens[index])!,y=Double(tokens[index+1])!;index+=2;return CGPoint(x:x,y:y) }
        let path=CGMutablePath()
        while index<tokens.count {
            let command=tokens[index];index+=1
            switch command {
            case "M": path.move(to:point())
            case "L": path.addLine(to:point())
            case "C": let c1=point(),c2=point(),end=point();path.addCurve(to:end,control1:c1,control2:c2)
            case "Z": path.closeSubpath()
            default: preconditionFailure("Unexpected bundled Sakuga path")
            }
        }
        return path
    }
}
#endif

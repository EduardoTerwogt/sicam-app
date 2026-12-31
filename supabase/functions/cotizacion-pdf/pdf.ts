import fontkit from "@pdf-lib/fontkit";
import { PDFDocument, type PDFFont, type PDFPage, rgb } from "pdf-lib";
import { LOGO, NEGRITA, NORMAL } from "./recursos.ts";

export type Partida = {
  descripcion: string;
  cantidad?: number | null;
  unitario?: number | null;
  importe?: number | null;
};

export type Cotizacion = {
  folio: string;
  fecha: string;
  empresa: string;
  obra?: string | null;
  contacto?: string | null;
  correo?: string | null;
  telefono?: string | null;
  partidas: Partida[];
  subtotal: number;
  otros?: number | null;
  iva?: number | null;
  total: number;
  // Solo en el PDF final firmado; ocupa el lugar de las notas.
  entrega?: {
    fecha: string;
    recibe: string;
    telefono?: string | null;
    comentario?: string | null;
    firma?: Uint8Array | null; // PNG; vacía si la entrega no la tuvo
  };
};

// Medidas del PDF actual, en puntos y desde la esquina superior izquierda.
const ALTO = 792;
const RENGLON = 13.49;
const X = [23.2, 71.7, 410.1, 455.2, 509.5, 588.7];
const VERDE = rgb(5 / 255, 72 / 255, 85 / 255);
const BLANCO = rgb(1, 1, 1);
const NEGRO = rgb(0, 0, 0);
const CELESTE = rgb(207 / 255, 226 / 255, 243 / 255);
const AZUL = rgb(17 / 255, 85 / 255, 204 / 255);

const formato = new Intl.NumberFormat("es-MX", {
  style: "currency",
  currency: "MXN",
});
const dinero = (n?: number | null) => n == null ? "" : formato.format(n);

function renglones(texto: string, fuente: PDFFont, ancho: number): string[] {
  const cabe = (t: string) => fuente.widthOfTextAtSize(t, 9) <= ancho;
  const salida = [""];
  for (const palabra of texto.split(" ")) {
    const intento = `${salida.at(-1)} ${palabra}`.trim();
    if (cabe(intento)) {
      salida[salida.length - 1] = intento;
      continue;
    }
    if (salida.at(-1)) salida.push("");
    for (const letra of palabra) {
      if (!cabe(salida.at(-1) + letra)) salida.push("");
      salida[salida.length - 1] += letra;
    }
  }
  return salida;
}

export async function crearPdf(
  c: Cotizacion,
): Promise<Uint8Array<ArrayBuffer>> {
  const doc = await PDFDocument.create();
  doc.registerFontkit(fontkit);
  const normal = await doc.embedFont(NORMAL, { subset: true });
  const negrita = await doc.embedFont(NEGRITA, { subset: true });
  const logo = await doc.embedPng(LOGO);
  let hoja: PDFPage;

  // Un símbolo que la letra no tiene sale como "?", para que se note.
  const conocidos = new Set(normal.getCharacterSet());
  const limpiar = (t: string) =>
    Array.from(
      t.normalize("NFC").replace(/\s+/g, " ").trim()
        .replace(/[∅⌀]/g, "Ø").replace(/′/g, "'"),
      (letra) => conocidos.has(letra.codePointAt(0)!) ? letra : "?",
    ).join("");

  type Estilo = {
    fuente?: PDFFont;
    size?: number;
    color?: typeof NEGRO;
    lado?: "izquierda" | "centro" | "derecha";
  };
  // Escribe dentro de una celda; si no cabe, reduce la letra.
  const texto = (
    t: string,
    [x1, x2]: number[],
    base: number,
    { fuente = normal, size = 9, color = NEGRO, lado = "izquierda" }: Estilo =
      {},
  ) => {
    t = limpiar(t);
    const espacio = x2 - x1 - 5;
    const ancho = fuente.widthOfTextAtSize(t, size);
    if (ancho > espacio) size *= espacio / ancho;
    const sobra = espacio - Math.min(ancho, espacio);
    const x = x1 + 2.5 +
      { izquierda: 0, centro: sobra / 2, derecha: sobra }[lado];
    hoja.drawText(t, { x, y: ALTO - base, size, font: fuente, color });
  };
  const caja = (
    x1: number,
    x2: number,
    y1: number,
    y2: number,
    verde = false,
  ) =>
    hoja.drawRectangle({
      x: x1,
      y: ALTO - y2,
      width: x2 - x1,
      height: y2 - y1,
      color: verde ? VERDE : undefined,
      borderColor: NEGRO,
      borderWidth: 0.6,
    });
  const titulo = (
    t: string,
    [x1, x2]: number[],
    y: number,
    alto: number,
    estilo: Estilo = {},
  ) => {
    caja(x1, x2, y, y + alto, true);
    texto(t, [x1, x2], y + alto - 3.2, {
      fuente: negrita,
      size: 10.8,
      color: BLANCO,
      ...estilo,
    });
  };
  type Filas = [string, string | null | undefined][];
  const lineasDe = (valor?: string | null) =>
    renglones(limpiar(valor ?? ""), normal, X[2] - X[1] - 5);
  const altoFicha = (filas: Filas) =>
    filas.reduce((suma, [, v]) => suma + lineasDe(v).length * RENGLON, 0);
  const ficha = (filas: Filas, y: number) => {
    for (const [nombre, valor] of filas) {
      const lineas = lineasDe(valor);
      const alto = lineas.length * RENGLON;
      titulo(nombre, [X[0], X[1]], y, alto);
      caja(X[1], X[2], y, y + alto);
      lineas.forEach((linea, n) =>
        texto(linea, [X[1], X[2]], y + (n + 1) * RENGLON - 3.6)
      );
      y += alto;
    }
    return y;
  };

  const recibido: Filas = c.entrega
    ? [
      ["Fecha:", c.entrega.fecha],
      ["Recibe:", c.entrega.recibe],
      ["Teléfono:", c.entrega.telefono],
      ["Coment.:", c.entrega.comentario],
    ]
    : [];
  // Bajo la tabla van los totales y, si hay entrega, sus datos y la firma.
  const finTabla = c.entrega ? 676 - altoFicha(recibido) : 665.3;
  const nuevaHoja = () => {
    hoja = doc.addPage([612, ALTO]);
    hoja.drawImage(logo, {
      x: X[0],
      y: ALTO - 98.5,
      width: 170,
      height: 170 * logo.height / logo.width,
    });
    const derecha: Estilo = { lado: "derecha" };
    texto(
      "Margíl No.27, Col. Centro (Área 2) Delg. Cuauhtemoc, C.P. 06010",
      [X[2] - 80, X[5]],
      40.7,
      derecha,
    );
    texto("sicam.ventas@gmail.com", [X[2], X[5]], 54.2, {
      ...derecha,
      color: AZUL,
    });
    texto("26-4659-83/55-1459-8720", [X[2], X[5]], 67.7, derecha);

    const inicio = ficha([
      ["Empresa:", c.empresa],
      ["Obra:", c.obra],
      ["Contacto:", c.contacto],
      ["Correo:", c.correo],
      ["Teléfono:", c.telefono],
    ], 112.3) + 13;
    if (inicio + 3 * RENGLON > finTabla) {
      throw new Error("Los datos del cliente no dejan lugar a la tabla");
    }
    let y = 112.3;
    for (
      const [nombre, valor, size] of [
        ["Fecha de cotización", c.fecha, 9.9],
        ["# de Cotización", c.folio, 9],
      ] as const
    ) {
      titulo(nombre, [X[4], X[5]], y, RENGLON, { size: 9, lado: "centro" });
      caja(X[4], X[5], y + RENGLON, y + 2 * RENGLON);
      texto(valor, [X[4], X[5]], y + 2 * RENGLON - 3.6, {
        size,
        lado: "centro",
      });
      y += 2 * RENGLON;
    }

    ["#", "Descripción", "Cantidad", "Unitario", "Importe"].forEach((t, i) => {
      titulo(t, [X[i], X[i + 1]], inicio, RENGLON, { lado: "centro" });
      caja(X[i], X[i + 1], inicio + RENGLON, finTabla);
    });
    return inicio + 2 * RENGLON - 2;
  };

  let y = nuevaHoja();
  c.partidas.forEach((p, i) => {
    const lineas = lineasDe(p.descripcion);
    lineas.forEach((linea, n) => {
      if (y > finTabla - 2) y = nuevaHoja();
      if (i % 2) {
        // Celda por celda, para no tapar las líneas de la tabla.
        X.slice(1).forEach((x2, k) =>
          hoja.drawRectangle({
            x: X[k] + 0.3,
            y: ALTO - y - 2,
            width: x2 - X[k] - 0.6,
            height: RENGLON,
            color: CELESTE,
          })
        );
      }
      if (n === 0) {
        texto(String(i + 1), [X[0], X[1]], y, { lado: "centro" });
        texto(p.cantidad?.toLocaleString("es-MX") ?? "", [X[2], X[3]], y, {
          lado: "centro",
        });
        texto(dinero(p.unitario), [X[3], X[4]], y, { lado: "derecha" });
        texto(dinero(p.importe), [X[4], X[5]], y, { lado: "derecha" });
      }
      texto(linea, [X[1], X[2]], y);
      y += RENGLON;
    });
  });

  y = finTabla;
  for (
    const [nombre, valor, size, alto] of [
      ["SUB TOTAL", c.subtotal, 9, RENGLON],
      ["OTROS", c.otros, 9, RENGLON],
      ["I.V.A", c.iva, 9, RENGLON],
      ["TOTAL", c.total, 11.7, 15],
    ] as const
  ) {
    titulo(nombre, [X[3], X[4]], y, alto, { size, lado: "derecha" });
    caja(X[4], X[5], y, y + alto);
    texto(dinero(valor), [X[4], X[5]], y + alto - 3.6, {
      fuente: negrita,
      size: size === 9 ? 9 : 10.8,
      lado: "centro",
    });
    y += alto;
  }

  if (c.entrega) {
    y = ficha(recibido, y);
    titulo("", [X[0], X[1]], y, 40);
    texto("Firma:", [X[0], X[1]], y + 23.5, {
      fuente: negrita,
      size: 10.8,
      color: BLANCO,
    });
    caja(X[1], X[2], y, y + 40);
    if (c.entrega.firma) {
      const firma = await doc.embedPng(c.entrega.firma);
      const { width, height } = firma.scaleToFit(X[2] - X[1] - 20, 38);
      hoja!.drawImage(firma, {
        x: X[1] + 10,
        y: ALTO - y - 39,
        width,
        height,
      });
    }
  } else {
    const notas = [
      "NOTA:",
      "PRECIO SUJETO A CAMBIO SIN PREVIO AVISO",
      c.iva == null
        ? "NO INCLUYE IVA NI COSTO DE ENVÍO"
        : "NO INCLUYE COSTO DE ENVÍO",
      "TODA CANCELACIÓN APLICARÁ UN 20% POR GASTOS ADMINISTRATIVOS",
    ];
    notas.forEach((nota, i) =>
      texto(nota, [X[0], X[3]], 731.4 + i * RENGLON, {
        size: 9.9,
        fuente: i ? normal : negrita,
      })
    );
  }
  return await doc.save() as Uint8Array<ArrayBuffer>;
}

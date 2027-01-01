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
  // Solo en el PDF final firmado; ocupa el lugar de las condiciones.
  entrega?: {
    fecha: string;
    recibe: string;
    telefono?: string | null;
    comentario?: string | null;
    firma?: Uint8Array | null; // PNG; vacía si la entrega no la tuvo
  };
};

// Medidas de la maqueta aprobada, en pixeles y desde la esquina superior izquierda. Al final la hoja se
// reduce a tamaño carta.
const ANCHO = 816;
const ALTO = 1056;
const IZQ = 48;
const DER = ANCHO - IZQ;
const FONDO = 990; // Abajo solo va el pie.
const X = [48, 91.2, 451.2, 537.6, 645.6, DER]; // Columnas de la tabla.
const LADOS = ["centro", "izquierda", "centro", "derecha", "derecha"] as const;
const TERCIO = 248; // De una columna de datos del cliente a la siguiente.
const MARCA = rgb(5 / 255, 71 / 255, 85 / 255);
const TEXTO = rgb(20 / 255, 33 / 255, 43 / 255);
const GRIS = rgb(86 / 255, 99 / 255, 114 / 255);
const LINEA = rgb(217 / 255, 224 / 255, 230 / 255);
const ALTERNO = rgb(237 / 255, 246 / 255, 249 / 255);

// Pocos productos, con renglones amplios; muchos, compactos.
const AMPLIO = {
  margen: 44,
  logo: 196,
  bajoLogo: 18,
  gap: 24,
  entreDatos: 14,
  titulos: 32,
  renglon: 44,
  letra: 14,
  linea: 18,
  aire: 12,
};
const COMPACTO: typeof AMPLIO = {
  margen: 28,
  logo: 170,
  bajoLogo: 12,
  gap: 12,
  entreDatos: 8,
  titulos: 26,
  renglon: 19.5,
  letra: 11.5,
  linea: 15.5,
  aire: 4,
};

const formato = new Intl.NumberFormat("es-MX", {
  style: "currency",
  currency: "MXN",
});
const dinero = (n?: number | null) => n == null ? "" : formato.format(n);

function renglones(
  texto: string,
  fuente: PDFFont,
  size: number,
  ancho: number,
): string[] {
  const cabe = (t: string) => fuente.widthOfTextAtSize(t, size) <= ancho;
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
  const firma = c.entrega?.firma && await doc.embedPng(c.entrega.firma);
  let hoja: PDFPage;

  // Un símbolo que la letra no tiene sale como "?", para que se note.
  const conocidos = new Set(normal.getCharacterSet());
  const limpiar = (t?: string | null) =>
    Array.from(
      (t ?? "").normalize("NFC").replace(/\s+/g, " ").trim()
        .replace(/[∅⌀]/g, "Ø"),
      (letra) => conocidos.has(letra.codePointAt(0)!) ? letra : "?",
    ).join("");

  type Estilo = {
    fuente?: PDFFont;
    size?: number;
    alto?: number;
    color?: typeof TEXTO;
    lado?: "izquierda" | "centro" | "derecha";
  };
  // Un renglón entre x1 y x2, a la mitad de su alto; si no cabe, reduce la letra.
  const texto = (
    t: string,
    [x1, x2]: number[],
    y: number,
    {
      fuente = normal,
      size = 13,
      alto = 18,
      color = TEXTO,
      lado = "izquierda",
    }: Estilo = {},
  ) => {
    const ancho = fuente.widthOfTextAtSize(t, size);
    const espacio = x2 - x1;
    if (ancho > espacio) size *= espacio / ancho;
    const sobra = Math.max(espacio - ancho, 0);
    const x = x1 + { izquierda: 0, centro: sobra / 2, derecha: sobra }[lado];
    // 0.364: la mitad de una mayúscula de Inter.
    const base = y + alto / 2 + size * 0.364;
    hoja.drawText(t, { x, y: ALTO - base, size, font: fuente, color });
  };
  const linea = (
    y: number,
    grueso: number,
    color: typeof TEXTO,
    x1 = IZQ,
    x2 = DER,
  ) =>
    hoja.drawRectangle({
      x: x1,
      y: ALTO - y - grueso,
      width: x2 - x1,
      height: grueso,
      color,
    });
  const tenue: Estilo = { size: 12, alto: 16, color: GRIS };
  const fuerte: Estilo = { fuente: negrita };

  // Nombre arriba y valor abajo, en los renglones que necesite.
  type Dato = {
    nombre: string;
    x: number;
    lineas: string[];
    estilo: Estilo;
  };
  const dato = (
    nombre: string,
    valor: string | null | undefined,
    x: number,
    ancho: number,
    fuente = negrita,
  ): Dato => ({
    nombre,
    x,
    lineas: renglones(limpiar(valor) || "—", fuente, 13, ancho),
    estilo: { fuente },
  });
  const altoDatos = (fila: Dato[]) =>
    16 + 18 * Math.max(...fila.map((d) => d.lineas.length));
  const datos = (fila: Dato[], y: number) => {
    for (const { nombre, x, lineas, estilo } of fila) {
      texto(nombre, [x, DER], y, tenue);
      lineas.forEach((l, n) => texto(l, [x, DER], y + 16 + n * 18, estilo));
    }
    return y + altoDatos(fila);
  };

  const cliente = [
    [
      dato("Empresa", c.empresa, IZQ, TERCIO - 24),
      dato("Obra", c.obra, IZQ + TERCIO, DER - IZQ - TERCIO),
    ],
    [
      dato("Contacto", c.contacto, IZQ, TERCIO - 24),
      dato("Teléfono", c.telefono, IZQ + TERCIO, TERCIO - 24),
      dato("Correo", c.correo, IZQ + 2 * TERCIO, TERCIO - 24),
    ],
  ];

  // Lo que va bajo la tabla: condiciones o datos de la entrega, totales y firma. Nunca se separa.
  const totales = [DER - 270, DER];
  const izquierda: Dato[] = c.entrega
    ? [
      dato("Entregado", c.entrega.fecha, IZQ, totales[0] - IZQ - 32),
      ...limpiar(c.entrega.comentario)
        ? [
          dato(
            "Comentarios",
            c.entrega.comentario,
            IZQ,
            totales[0] - IZQ - 32,
            normal,
          ),
        ]
        : [],
    ]
    : [];
  const condiciones = [
    "Precio sujeto a cambio sin previo aviso.",
    c.iva == null
      ? "No incluye IVA ni costo de envío."
      : "No incluye costo de envío.",
    "Toda cancelación aplicará un 20% por gastos administrativos.",
  ];
  const ALTO_TOTALES = 111;
  const ANCHO_FIRMA = 260;
  const enFirma = (valor?: string | null) =>
    renglones(limpiar(valor), normal, 13, ANCHO_FIRMA);
  const bajoFirma: [string, Estilo][] = c.entrega
    ? [
      ["Firma de recibido", fuerte],
      ...enFirma(c.entrega.recibe).map((l): [string, Estilo] => [l, {}]),
      ["Teléfono", fuerte],
      ...enFirma(c.entrega.telefono).map((l): [string, Estilo] => [l, {}]),
    ]
    : [];
  const altoCierre = (m: typeof AMPLIO) =>
    c.entrega
      ? Math.max(
        ALTO_TOTALES,
        izquierda.reduce((suma, d) => suma + altoDatos([d]) + 14, -14),
      ) + m.gap + 90 + bajoFirma.length * 17
      : ALTO_TOTALES;

  const enTabla = (m: typeof AMPLIO) =>
    c.partidas.map((p) =>
      renglones(limpiar(p.descripcion), normal, m.letra, X[2] - X[1] - 16)
    );
  const altoRenglon = (m: typeof AMPLIO, lineas: number) =>
    Math.max(m.renglon, lineas * m.linea + m.aire);
  const finLogo = (m: typeof AMPLIO) =>
    m.margen + m.logo * logo.height / logo.width;
  const altoEncabezado = (m: typeof AMPLIO) =>
    finLogo(m) + m.bajoLogo + 3 + m.gap;
  const altoCliente = (m: typeof AMPLIO) =>
    altoDatos(cliente[0]) + m.entreDatos + altoDatos(cliente[1]) + m.gap;
  const cabeAmplio = altoEncabezado(AMPLIO) + altoCliente(AMPLIO) +
      AMPLIO.titulos +
      enTabla(AMPLIO).reduce((s, l) => s + altoRenglon(AMPLIO, l.length), 0) +
      AMPLIO.gap + altoCierre(AMPLIO) <= FONDO;
  const m = cabeAmplio ? AMPLIO : COMPACTO;

  const nuevaHoja = () => {
    hoja = doc.addPage([ANCHO, ALTO]);
    const bajo = finLogo(m);
    hoja.drawImage(logo, {
      x: IZQ,
      y: ALTO - bajo,
      width: m.logo,
      height: bajo - m.margen,
    });
    linea(bajo + m.bajoLogo, 3, MARCA);
    linea(1002, 1, LINEA);
    texto(
      "Margíl No.27, Col. Centro (Área 2) Delg. Cuauhtemoc, C.P. 06010",
      [IZQ, DER],
      1012,
      tenue,
    );
    texto("sicam.ventas@gmail.com", [442, 582], 1012, {
      ...tenue,
      lado: "centro",
    });
    texto("26-4659-83/55-1459-8720", [IZQ, DER], 1012, {
      ...tenue,
      lado: "derecha",
    });
    return altoEncabezado(m);
  };
  const titulos = (y: number) => {
    ["#", "Descripción", "Cantidad", "Unitario", "Importe"].forEach((t, i) =>
      texto(t, [X[i] + 8, X[i + 1] - 8], y, {
        ...tenue,
        fuente: negrita,
        alto: m.titulos,
        lado: LADOS[i],
      })
    );
    linea(y + m.titulos - 1.5, 1.5, MARCA);
    return y + m.titulos;
  };

  let y = nuevaHoja();
  y = datos(cliente[0], y) + m.entreDatos;
  y = datos(cliente[1], y) + m.gap;
  if (y + m.titulos + 3 * m.renglon > FONDO) {
    throw new Error("Los datos del cliente no dejan lugar a la tabla");
  }
  y = titulos(y);
  let arriba = y;
  enTabla(m).forEach((lineas, i) => {
    const p = c.partidas[i];
    for (let desde = 0; desde < lineas.length;) {
      let caben = Math.floor((FONDO - y - m.aire) / m.linea);
      // Un renglón solo se parte si no cabe ni en una hoja vacía.
      if (
        y > arriba &&
        y + altoRenglon(m, lineas.length - desde) > FONDO
      ) {
        y = arriba = titulos(nuevaHoja());
        caben = Math.floor((FONDO - y - m.aire) / m.linea);
      }
      const parte = lineas.slice(desde, desde + caben);
      const alto = altoRenglon(m, parte.length);
      if (m === AMPLIO) linea(y + alto - 1, 1, LINEA);
      else if (i % 2) linea(y, alto, ALTERNO);
      const inicio = y + (alto - parte.length * m.linea) / 2;
      const celda = (t: string, col: number, n: number, estilo?: Estilo) =>
        texto(t, [X[col] + 8, X[col + 1] - 8], inicio + n * m.linea, {
          size: m.letra,
          alto: m.linea,
          lado: LADOS[col],
          ...estilo,
        });
      if (desde === 0) {
        celda(String(i + 1), 0, 0, { color: GRIS });
        celda(p.cantidad?.toLocaleString("es-MX") ?? "", 2, 0);
        celda(dinero(p.unitario), 3, 0);
        celda(dinero(p.importe), 4, 0, fuerte);
      }
      parte.forEach((l, n) => celda(l, 1, n));
      y += alto;
      desde += parte.length;
    }
  });

  y += m.gap;
  if (y + altoCierre(m) > FONDO) y = nuevaHoja();
  if (y + altoCierre(m) > FONDO) {
    throw new Error("Los datos de la entrega no caben en una hoja");
  }
  let yTotal = y;
  for (
    const [nombre, valor] of [
      ["Subtotal", dinero(c.subtotal)],
      ["Otros", dinero(c.otros ?? 0)],
      ["IVA", c.iva == null ? "No incluido" : dinero(c.iva)],
    ]
  ) {
    const celda = [totales[0] + 12, totales[1] - 12];
    texto(nombre, celda, yTotal + 3, { color: GRIS });
    texto(valor, celda, yTotal + 3, { lado: "derecha" });
    yTotal += 24;
  }
  linea(yTotal + 5, 1, LINEA, ...totales);
  texto("Total", [totales[0] + 12, totales[1]], yTotal + 15, {
    ...fuerte,
    size: 15,
    alto: 24,
  });
  texto(dinero(c.total), [totales[0] + 70, totales[1] - 12], yTotal + 15, {
    ...fuerte,
    size: 19,
    alto: 24,
    lado: "derecha",
  });

  if (c.entrega) {
    let yDato = y;
    for (const d of izquierda) yDato = datos([d], yDato) + 14;
    y = Math.max(y + ALTO_TOTALES, yDato - 14) + m.gap;
    const caja = [(ANCHO - ANCHO_FIRMA) / 2, (ANCHO + ANCHO_FIRMA) / 2];
    if (firma) {
      const { width, height } = firma.scaleToFit(ANCHO_FIRMA, 80);
      hoja!.drawImage(firma, {
        x: (ANCHO - width) / 2,
        y: ALTO - y - 80,
        width,
        height,
      });
    }
    linea(y + 83, 1, TEXTO, ...caja);
    bajoFirma.forEach(([t, estilo], n) =>
      texto(t, caja, y + 90 + n * 17, { ...estilo, alto: 17, lado: "centro" })
    );
  } else {
    texto("Condiciones", [IZQ, totales[0]], y, { ...fuerte, color: MARCA });
    condiciones.forEach((nota, n) =>
      texto(nota, [IZQ, totales[0] - 32], y + 18 + n * 17, {
        ...tenue,
        alto: 17,
      })
    );
  }

  // Al final, cuando ya se sabe cuántas hojas son.
  const hojas = doc.getPages();
  hojas.forEach((una, n) => {
    hoja = una;
    // Centrados con el logo y escritos de abajo hacia arriba.
    const renglonesDe = hojas.length > 1 ? 3 : 2;
    const altoTextos = renglonesDe * 17 + (c.entrega ? 0 : 30);
    let yDato = (m.margen + finLogo(m) + altoTextos) / 2;
    for (
      const [nombre, valor] of [
        ...hojas.length > 1 ? [["Hoja", `${n + 1} de ${hojas.length}`]] : [],
        ["Fecha", limpiar(c.fecha)],
        ["Folio", limpiar(c.folio)],
      ]
    ) {
      yDato -= 17;
      const ancho = negrita.widthOfTextAtSize(valor, 13);
      const derecha: Estilo = { alto: 17, lado: "derecha" };
      texto(valor, [IZQ, DER], yDato, { ...fuerte, ...derecha });
      texto(nombre, [IZQ, DER - ancho - 8], yDato, { ...tenue, ...derecha });
    }
    // El final ya es una venta: no lleva título.
    if (!c.entrega) {
      texto("COTIZACIÓN", [IZQ, DER], yDato - 30, {
        ...fuerte,
        size: 23.3,
        alto: 28,
        color: MARCA,
        lado: "derecha",
      });
    }
    hoja.scale(612 / ANCHO, 612 / ANCHO);
  });
  return await doc.save() as Uint8Array<ArrayBuffer>;
}

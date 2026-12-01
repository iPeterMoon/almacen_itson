import { ESTADOS_ACTIVO, ESTADOS_VIGENTES, estadosAFiltrar } from './listar-activos.dto';

// AI-44 · Estados que consulta GET /activos según los filtros. El buscador de la
// boleta usa soloVigentes: solo DISPONIBLE y EN_PRESTAMO.
describe('estadosAFiltrar', () => {
  it('soloVigentes pide solo DISPONIBLE y EN_PRESTAMO', () => {
    expect(estadosAFiltrar({ soloVigentes: true })).toEqual(['DISPONIBLE', 'EN_PRESTAMO']);
  });

  it('soloVigentes deja fuera baja, robo/extravío y reparación', () => {
    const fuera = ESTADOS_ACTIVO.filter((estado) => !ESTADOS_VIGENTES.includes(estado));

    expect(fuera).toEqual(['EN_REPARACION', 'ROBO_EXTRAVIO', 'DE_BAJA']);
    for (const estado of fuera) {
      expect(estadosAFiltrar({ soloVigentes: true })).not.toContain(estado);
    }
  });

  it('soloVigentes prevalece sobre un estado fuera de uso', () => {
    expect(estadosAFiltrar({ soloVigentes: true, estado: 'DE_BAJA' })).toEqual([
      'DISPONIBLE',
      'EN_PRESTAMO',
    ]);
  });

  it('soloPrestables prevalece sobre soloVigentes', () => {
    expect(estadosAFiltrar({ soloPrestables: true, soloVigentes: true })).toEqual(['DISPONIBLE']);
  });

  it('con estado y sin atajos filtra solo ese estado', () => {
    expect(estadosAFiltrar({ estado: 'EN_REPARACION' })).toEqual(['EN_REPARACION']);
  });

  it('sin filtros no limita por estado', () => {
    expect(estadosAFiltrar({})).toEqual([]);
    expect(estadosAFiltrar({ soloVigentes: false })).toEqual([]);
  });
});

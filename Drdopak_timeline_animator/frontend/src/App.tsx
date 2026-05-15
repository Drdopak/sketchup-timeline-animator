import { useEffect, useState, useRef } from 'react';
import './App.css';

declare global {
  interface Window {
    sketchup?: {
      ui_ready: () => void;
      record_keyframe: (frame: number, scenarioId: string) => void;
      seek_frame: (frame: number, scenarioId: string) => void;
      delete_keyframe: (entityId: string, frame: number, scenarioId: string) => void;
      clear_all_keyframes: (scenarioId: string) => void;
      highlight_entity: (entityId: string, parentId: string) => void;
      select_entity: (entityId: string, parentId: string) => void;
      set_active_scenario: (id: string) => void;
      save_scenarios: (scenariosJson: string) => void;
      delete_scenario_data?: (scenarioId: string) => void;
      toggle_playback?: () => void;
      stop_playback?: () => void;
      move_keyframe?: (entityId: string, oldFrame: number, newFrame: number, scenarioId: string) => void;
    };
    receiveSketchUpData: (data: SketchUpEntity[]) => void;
    receiveScenarios: (scenarios: Scenario[], activeId: string) => void;
    onPlaybackStateChanged?: (isPlaying: boolean, frame: number) => void;
    onFrameUpdated?: (frame: number) => void;
    onActiveScenarioChanged?: (id: string) => void;
  }
}

interface Scenario {
  id: string;
  name: string;
}

interface SketchUpEntity {
  id: string;
  name: string;
  type: string;
  parent_id?: string;
  keyframes: number[];
}

const TOTAL_FRAMES = 200;
const FRAME_WIDTH = 15;

function App() {
  const [scenarios, setScenarios] = useState<Scenario[]>([{ id: 'default', name: 'Сценарий 1' }]);
  const [activeScenarioId, setActiveScenarioId] = useState<string>('default');
  const [editingScenarioId, setEditingScenarioId] = useState<string | null>(null);
  const [editingName, setEditingName] = useState('');

  const [entities, setEntities] = useState<SketchUpEntity[]>([]);
  const [currentFrame, setCurrentFrame] = useState(0);
  const [isDragging, setIsDragging] = useState(false);
  const [isPlaying, setIsPlaying] = useState(false);
  
  // Состояние для перетаскивания ключевого кадра
  interface DraggedKeyframe {
    entityId: string;
    originalFrame: number;
    currentFrame: number;
  }
  const [draggedKeyframe, setDraggedKeyframe] = useState<DraggedKeyframe | null>(null);
  
  const timelineRef = useRef<HTMLDivElement>(null);
  const sidebarScrollRef = useRef<HTMLDivElement>(null);
  const timelineScrollRef = useRef<HTMLDivElement>(null);
  const playIntervalRef = useRef<number | null>(null);
  const hoverTimeoutRef = useRef<number | null>(null);
  
  // Синхронизация вертикального скролла
  const handleSidebarScroll = () => {
    if (sidebarScrollRef.current && timelineScrollRef.current) {
      if (timelineScrollRef.current.scrollTop !== sidebarScrollRef.current.scrollTop) {
        timelineScrollRef.current.scrollTop = sidebarScrollRef.current.scrollTop;
      }
    }
  };

  const handleTimelineScroll = () => {
    if (sidebarScrollRef.current && timelineScrollRef.current) {
      if (sidebarScrollRef.current.scrollTop !== timelineScrollRef.current.scrollTop) {
        sidebarScrollRef.current.scrollTop = timelineScrollRef.current.scrollTop;
      }
    }
  };

  useEffect(() => {
    window.receiveSketchUpData = (data: SketchUpEntity[]) => {
      setEntities(data);
    };
    window.receiveScenarios = (scenariosData: Scenario[], activeId: string) => {
      setScenarios(scenariosData);
      setActiveScenarioId(activeId);
    };
    window.onPlaybackStateChanged = (playing: boolean, frame: number) => {
      setIsPlaying(playing);
      setCurrentFrame(frame);
    };
    window.onFrameUpdated = (frame: number) => {
      setCurrentFrame(frame);
    };
    window.onActiveScenarioChanged = (id: string) => {
      setActiveScenarioId(id);
      setCurrentFrame(0);
      setIsPlaying(false);
    };

    if (window.sketchup?.ui_ready) {
      window.sketchup.ui_ready();
    } else {
      setTimeout(() => {
        setEntities([
          { id: "1", name: "Робот", type: "Component", keyframes: [0, 30] },
          { id: "2", name: "Левая Рука", type: "Group", parent_id: "1", keyframes: [10, 45] },
          { id: "3", name: "Правая Рука", type: "Group", parent_id: "1", keyframes: [20] }
        ]);
      }, 500);
    }
  }, []);

  const handleTimelineMouseDown = (e: React.MouseEvent) => {
    setIsDragging(true);
    if (isPlaying && window.sketchup?.toggle_playback) {
      window.sketchup.toggle_playback();
    }
    updateFrameFromMouse(e.clientX);
  };

  const updateFrameFromMouse = (clientX: number) => {
    if (!timelineRef.current) return;
    const rect = timelineRef.current.getBoundingClientRect();
    const x = clientX - rect.left;
    let frame = Math.round(x / FRAME_WIDTH);
    
    if (frame < 0) frame = 0;
    if (frame > TOTAL_FRAMES) frame = TOTAL_FRAMES;
    
    setCurrentFrame(frame);
    
    if (window.sketchup?.seek_frame) {
      window.sketchup.seek_frame(frame, activeScenarioId);
    }
  };

  useEffect(() => {
    const handleMouseMove = (e: MouseEvent) => {
      if (isDragging) updateFrameFromMouse(e.clientX);
    };
    const handleMouseUp = () => {
      setIsDragging(false);
    };

    if (isDragging) {
      window.addEventListener('mousemove', handleMouseMove);
      window.addEventListener('mouseup', handleMouseUp);
    }
    return () => {
      window.removeEventListener('mousemove', handleMouseMove);
      window.removeEventListener('mouseup', handleMouseUp);
    };
  }, [isDragging]);

  const handleKeyframeMouseDown = (entityId: string, frame: number, e: React.MouseEvent) => {
    e.stopPropagation(); // Предотвращаем скролл таймлайна при клике по ромбику
    setDraggedKeyframe({
      entityId,
      originalFrame: frame,
      currentFrame: frame,
    });
  };

  useEffect(() => {
    const handleMouseMove = (e: MouseEvent) => {
      if (!draggedKeyframe || !timelineRef.current) return;
      
      const rect = timelineRef.current.getBoundingClientRect();
      const x = e.clientX - rect.left;
      let frame = Math.round(x / FRAME_WIDTH);
      
      if (frame < 0) frame = 0;
      if (frame > TOTAL_FRAMES) frame = TOTAL_FRAMES;
      
      setDraggedKeyframe(prev => prev ? { ...prev, currentFrame: frame } : null);
    };

    const handleMouseUp = () => {
      if (draggedKeyframe) {
        if (draggedKeyframe.currentFrame !== draggedKeyframe.originalFrame) {
          // Отправляем запрос в SketchUp для изменения модели
          if (window.sketchup?.move_keyframe) {
            window.sketchup.move_keyframe(
              draggedKeyframe.entityId,
              draggedKeyframe.originalFrame,
              draggedKeyframe.currentFrame,
              activeScenarioId
            );
          }
          
          // Оптимистично обновляем состояние, чтобы не было рывков при перерисовке
          setEntities(prevEntities => {
            return prevEntities.map(ent => {
              if (ent.id === draggedKeyframe.entityId) {
                const newKfs = ent.keyframes.filter(f => f !== draggedKeyframe.originalFrame);
                if (!newKfs.includes(draggedKeyframe.currentFrame)) {
                  newKfs.push(draggedKeyframe.currentFrame);
                }
                newKfs.sort((a, b) => a - b);
                return { ...ent, keyframes: newKfs };
              }
              return ent;
            });
          });
        }
        setDraggedKeyframe(null);
      }
    };

    if (draggedKeyframe) {
      window.addEventListener('mousemove', handleMouseMove);
      window.addEventListener('mouseup', handleMouseUp);
    }

    return () => {
      window.removeEventListener('mousemove', handleMouseMove);
      window.removeEventListener('mouseup', handleMouseUp);
    };
  }, [draggedKeyframe, activeScenarioId]);

  useEffect(() => {
    // Запускаем таймер только для автономной отладки вне SketchUp
    if (isPlaying && !window.sketchup) {
      // Запускаем таймер (30 FPS)
      playIntervalRef.current = window.setInterval(() => {
        setCurrentFrame(prev => {
          let nextFrame = prev + 1;
          if (nextFrame > TOTAL_FRAMES) nextFrame = 0; // Зацикливаем
          return nextFrame;
        });
      }, 1000 / 30);
    } else {
      if (playIntervalRef.current) clearInterval(playIntervalRef.current);
    }
    return () => {
      if (playIntervalRef.current) clearInterval(playIntervalRef.current);
    };
  }, [isPlaying]);

  const togglePlay = () => {
    if (window.sketchup?.toggle_playback) {
      window.sketchup.toggle_playback();
    } else {
      setIsPlaying(!isPlaying);
    }
  };

  const handleStop = () => {
    if (window.sketchup?.stop_playback) {
      window.sketchup.stop_playback();
    } else {
      setIsPlaying(false);
      setCurrentFrame(0);
    }
  };


  const handleRecordKeyframe = () => {
    if (window.sketchup?.record_keyframe) {
      window.sketchup.record_keyframe(currentFrame, activeScenarioId);
    } else {
      alert("Ключ записан! (Только в SketchUp)");
    }
  };

  const handleClearAll = () => {
    if (window.sketchup?.clear_all_keyframes) {
      window.sketchup.clear_all_keyframes(activeScenarioId);
    }
  };

  const handleDeleteKeyframe = (entityId: string, frame: number, e: React.MouseEvent) => {
    e.stopPropagation();
    if (window.sketchup?.delete_keyframe) {
      window.sketchup.delete_keyframe(entityId, frame, activeScenarioId);
    }
  };

  const handleScenarioClick = (id: string) => {
    if (id !== activeScenarioId) {
      setActiveScenarioId(id);
      setCurrentFrame(0);
      setIsPlaying(false);
      if (window.sketchup?.set_active_scenario) {
        window.sketchup.set_active_scenario(id);
      }
    }
  };

  const handleScenarioDoubleClick = (id: string, name: string) => {
    setEditingScenarioId(id);
    setEditingName(name);
  };

  const finishEditing = (id: string) => {
    setEditingScenarioId(null);
    if (!editingName.trim()) return;
    const newScenarios = scenarios.map(s => s.id === id ? { ...s, name: editingName.trim() } : s);
    setScenarios(newScenarios);
    if (window.sketchup?.save_scenarios) {
      window.sketchup.save_scenarios(JSON.stringify(newScenarios));
    }
  };

  const handleAddScenario = () => {
    const newId = 'scenario_' + Date.now();
    const newScenarios = [...scenarios, { id: newId, name: `Сценарий ${scenarios.length + 1}` }];
    setScenarios(newScenarios);
    if (window.sketchup?.save_scenarios) {
      window.sketchup.save_scenarios(JSON.stringify(newScenarios));
    }
    handleScenarioClick(newId);
  };

  const handleDeleteScenario = (id: string, name: string, e: React.MouseEvent) => {
    e.stopPropagation();
    
    if (scenarios.length <= 1) {
      alert("Должен остаться хотя бы один сценарий.");
      return;
    }

    const confirmed = window.confirm(`Вы уверены, что хотите удалить сценарий "${name}" и все его ключи?`);
    if (!confirmed) return;

    const newScenarios = scenarios.filter(s => s.id !== id);
    setScenarios(newScenarios);

    if (window.sketchup?.save_scenarios) {
      window.sketchup.save_scenarios(JSON.stringify(newScenarios));
    }

    if (window.sketchup?.delete_scenario_data) {
      window.sketchup.delete_scenario_data(id);
    }

    if (id === activeScenarioId) {
      const nextActiveScenarioId = newScenarios[0].id;
      handleScenarioClick(nextActiveScenarioId);
    }
  };

  const handleMouseEnter = (id: string, parentId?: string) => {
    if (hoverTimeoutRef.current) {
      window.clearTimeout(hoverTimeoutRef.current);
      hoverTimeoutRef.current = null;
    }
    if (window.sketchup?.highlight_entity) {
      window.sketchup.highlight_entity(id, parentId || "");
    }
  };

  const handleMouseLeave = () => {
    if (hoverTimeoutRef.current) {
      window.clearTimeout(hoverTimeoutRef.current);
    }
    // 50мс задержка, чтобы при быстром переходе с одного элемента на другой 
    // не происходило мерцания инструмента (pop/push) в SketchUp.
    hoverTimeoutRef.current = window.setTimeout(() => {
      if (window.sketchup?.highlight_entity) {
        window.sketchup.highlight_entity("", "");
      }
      hoverTimeoutRef.current = null;
    }, 50);
  };

  const handleSelect = (id: string, parentId?: string) => {
    if (window.sketchup?.select_entity) {
      window.sketchup.select_entity(id, parentId || "");
    }
  };

  const ticks = [];
  for (let i = 0; i <= TOTAL_FRAMES; i += 5) {
    ticks.push(
      <div key={i} className="timeline-tick" style={{ left: i * FRAME_WIDTH }}>
        <div className="tick-label">{i}</div>
        <div className="tick-mark"></div>
      </div>
    );
  }

  return (
    <div className="app-container">
      {/* ПАНЕЛЬ СЦЕНАРИЕВ */}
      <div className="scenarios-tabs">
        {scenarios.map(s => (
          <div 
            key={s.id} 
            className={`scenario-tab ${s.id === activeScenarioId ? 'active' : ''}`}
            onClick={() => handleScenarioClick(s.id)}
            onDoubleClick={() => handleScenarioDoubleClick(s.id, s.name)}
            title="Двойной клик для переименования"
          >
            {editingScenarioId === s.id ? (
              <input
                autoFocus
                value={editingName}
                onChange={e => setEditingName(e.target.value)}
                onBlur={() => finishEditing(s.id)}
                onKeyDown={e => { if (e.key === 'Enter') finishEditing(s.id); }}
              />
            ) : (
              <>
                <span>{s.name}</span>
                {scenarios.length > 1 && (
                  <button 
                    className="delete-scenario-tab-btn" 
                    onClick={(e) => handleDeleteScenario(s.id, s.name, e)}
                    title="Удалить сценарий"
                  >
                    ×
                  </button>
                )}
              </>
            )}
          </div>
        ))}
        <button className="add-scenario-btn" onClick={handleAddScenario} title="Создать сценарий">+</button>
      </div>

      <div className="main-content">
        {/* ЛЕВАЯ ПАНЕЛЬ */}
        <div className="sidebar">
        <div className="sidebar-header">
          <h3>Слои ({entities.length})</h3>
        </div>
        <div className="sidebar-ruler-spacer"></div>
        <div 
          className="sidebar-content" 
          ref={sidebarScrollRef} 
          onScroll={handleSidebarScroll}
        >
          {entities.length === 0 ? (
            <p className="empty-text">Выделите компонент...</p>
          ) : (
            <ul className="entity-list">
              {entities.map(ent => (
                <li 
                  key={ent.id} 
                  className={ent.parent_id ? 'child-item' : 'parent-item'}
                  onMouseEnter={() => handleMouseEnter(ent.id, ent.parent_id)}
                  onMouseLeave={handleMouseLeave}
                  onClick={() => handleSelect(ent.id, ent.parent_id)}
                  title="Наведите для подсветки, кликните для выбора в SketchUp"
                >
                  <span className="entity-name">{ent.name}</span>
                  <span className="badge">{ent.type === 'Group' ? 'Grp' : 'Cmp'}</span>
                </li>
              ))}
            </ul>
          )}
        </div>
      </div>

      {/* ПРАВАЯ ПАНЕЛЬ */}
      <div 
        className="timeline-area" 
        ref={timelineScrollRef}
        onScroll={handleTimelineScroll}
      >
        {/* Панель инструментов */}
        <div className="timeline-toolbar">
          <button className={`tool-btn play-btn ${isPlaying ? 'playing' : ''}`} onClick={togglePlay}>
            {isPlaying ? '⏸ Пауза' : '▶ Play'}
          </button>
          
          <button className="tool-btn stop-btn" onClick={handleStop}>
            ■ Стоп
          </button>
          
          <button className="tool-btn record-btn" onClick={handleRecordKeyframe}>
            <span>♦</span> Добавить ключ ({currentFrame})
          </button>

          <button className="tool-btn clear-btn" onClick={handleClearAll}>
            ✖ Очистить всё
          </button>
        </div>

        {/* Шапка с линейкой */}
        <div 
          className="timeline-ruler" 
          ref={timelineRef}
          onMouseDown={handleTimelineMouseDown}
          style={{ width: TOTAL_FRAMES * FRAME_WIDTH + 50 }}
        >
          {ticks}
          
          <div className="playhead" style={{ left: currentFrame * FRAME_WIDTH }}>
            <div className="playhead-head">
              <span>{currentFrame}</span>
            </div>
            <div className="playhead-line"></div>
          </div>
        </div>

        {/* Дорожки */}
        <div className="timeline-tracks" style={{ width: TOTAL_FRAMES * FRAME_WIDTH + 50 }}>
          {entities.map(ent => (
            <div key={`track-${ent.id}`} className="timeline-track">
              <div className="track-grid-bg" style={{ backgroundSize: `${FRAME_WIDTH}px 100%` }}></div>
              
              {/* Рендерим ромбики (ключевые кадры) */}
              {ent.keyframes?.map(frame => {
                const isBeingDragged = draggedKeyframe && 
                                     draggedKeyframe.entityId === ent.id && 
                                     draggedKeyframe.originalFrame === frame;
                const displayFrame = isBeingDragged ? draggedKeyframe.currentFrame : frame;
                
                return (
                  <div 
                    key={`kf-${ent.id}-${frame}`} 
                    className={`keyframe-diamond ${isBeingDragged ? 'dragging' : ''}`} 
                    style={{ left: displayFrame * FRAME_WIDTH }}
                    title={`Кадр ${displayFrame} (Драг для перемещения, двойной клик для удаления)`}
                    onMouseDown={(e) => handleKeyframeMouseDown(ent.id, frame, e)}
                    onDoubleClick={(e) => handleDeleteKeyframe(ent.id, frame, e)}
                  />
                );
              })}
            </div>
          ))}
        </div>
        </div>
      </div>
    </div>
  );
}

export default App;

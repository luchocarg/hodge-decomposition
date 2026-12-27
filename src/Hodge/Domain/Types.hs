{-# LANGUAGE GeneralizedNewtypeDeriving #-}
{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE StrictData #-}

module Hodge.Domain.Types
    ( NodeIdentifier(..)
    , EdgeIdentifier(..)
    , FlowAmount
    , EdgeWeight
    , PotentialValue
    , SolverConfig(..)
    , defaultSolverConfig
    , SolverDiagnostics(..)
    , zeroSolverDiagnostics
    , ErrorCode(..)
    , errorCodeText
    , ValidationError(..)
    , InternalEdge(..)
    , ComputationalGraph(..)
    , CalculatedEdgeResult(..)
    , CalculatedNodeResult(..)
    , SimulationResult(..)
    ) where

import Data.Map.Strict (Map)
import Data.Text (Text)

-- | Unique ID for a node in the graph.
newtype NodeIdentifier = NodeIdentifier Int
    deriving stock (Show, Eq, Ord)
    deriving newtype (Num, Integral, Real, Enum)

-- | Unique ID for an edge in the graph.
newtype EdgeIdentifier = EdgeIdentifier Int
    deriving stock (Show, Eq, Ord)
    deriving newtype (Num, Integral, Real, Enum)

-- | Scalar amount of flow passing through an edge.
type FlowAmount = Double

-- | Strictly positive weight associated with an edge.
type EdgeWeight = Double

-- | Scalar potential value associated with a node.
type PotentialValue = Double

-- | Configuration for the Preconditioned Conjugate Gradient solver.
data SolverConfig = SolverConfig
    { solverTolerance     :: !Double
    , solverMaxIterations :: !(Maybe Int)
    } deriving (Show, Eq)

-- | Default solver settings from the 0.2.0.0 technical specification.
defaultSolverConfig :: SolverConfig
defaultSolverConfig = SolverConfig
    { solverTolerance     = 1e-10
    , solverMaxIterations = Nothing
    }

-- | Numerical convergence diagnostics for an iterative linear solve.
data SolverDiagnostics = SolverDiagnostics
    { solverIterations  :: !Int
    , solverConverged   :: !Bool
    , solverResidualInf :: !Double
    , solverResidualL2  :: !Double
    } deriving (Show, Eq)

-- | Diagnostics for a trivial zero-iteration exact solve.
zeroSolverDiagnostics :: SolverDiagnostics
zeroSolverDiagnostics = SolverDiagnostics
    { solverIterations  = 0
    , solverConverged   = True
    , solverResidualInf = 0.0
    , solverResidualL2  = 0.0
    }

-- | Machine-readable error codes for decoding and semantic validation.
data ErrorCode
    = JsonDecodeError
    | EmptyGraph
    | DuplicateNodeId
    | DuplicateEdgeId
    | UnknownEndpoint
    | NonFiniteFlow
    | InvalidWeight
    | SelfComparison
    | InvalidSolverConfig
    deriving (Show, Eq, Ord, Enum, Bounded)

-- | Canonical wire representation for 'ErrorCode'.
errorCodeText :: ErrorCode -> Text
errorCodeText JsonDecodeError     = "JSON_DECODE_ERROR"
errorCodeText EmptyGraph          = "EMPTY_GRAPH"
errorCodeText DuplicateNodeId     = "DUPLICATE_NODE_ID"
errorCodeText DuplicateEdgeId     = "DUPLICATE_EDGE_ID"
errorCodeText UnknownEndpoint     = "UNKNOWN_ENDPOINT"
errorCodeText NonFiniteFlow       = "NON_FINITE_FLOW"
errorCodeText InvalidWeight       = "INVALID_WEIGHT"
errorCodeText SelfComparison      = "SELF_COMPARISON"
errorCodeText InvalidSolverConfig = "INVALID_SOLVER_CONFIG"

-- | Structured validation error carrying a machine-readable code and message.
data ValidationError = ValidationError
    { validationErrorCode    :: !ErrorCode
    , validationErrorMessage :: !Text
    } deriving (Show, Eq)

-- | Internal representation of a directed weighted edge with metadata.
data InternalEdge = InternalEdge
    { edgeIdentifier  :: EdgeIdentifier  -- ^ Unique ID for the edge
    , sourceNode      :: NodeIdentifier  -- ^ Origin node of the flow
    , destinationNode :: NodeIdentifier  -- ^ Target node of the flow
    , currentFlow     :: FlowAmount      -- ^ Raw flow magnitude
    , edgeWeight      :: EdgeWeight      -- ^ Strictly positive edge weight
    } deriving (Show, Eq)

-- | A graph represented as an adjacency map of outgoing edges.
newtype ComputationalGraph = ComputationalGraph (Map NodeIdentifier [InternalEdge])
    deriving (Show, Eq)

-- | Resulting physical components for a specific edge after decomposition.
data CalculatedEdgeResult = CalculatedEdgeResult
    { resultEdgeIdentifier :: EdgeIdentifier -- ^ ID of the processed edge
    , resultSource         :: NodeIdentifier -- ^ Source node
    , resultTarget         :: NodeIdentifier -- ^ Target node
    , gradientComponent    :: FlowAmount     -- ^ Irrotational component
    , rotationalComponent  :: FlowAmount     -- ^ Residual solenoidal component
    } deriving (Show, Eq)

-- | Resulting physical state for a specific node after potential resolution.
data CalculatedNodeResult = CalculatedNodeResult
    { resultNodeIdentifier :: NodeIdentifier -- ^ ID of the node
    , divergenceValue      :: FlowAmount     -- ^ Net weighted flow divergence at this node
    , potentialValue       :: PotentialValue -- ^ Scalar potential solved via Poisson
    , nodeComponent        :: Int            -- ^ Zero-based connected component index
    } deriving (Show, Eq)

-- | Aggregated results of a graph decomposition simulation.
data SimulationResult = SimulationResult
    { nodeResults          :: [CalculatedNodeResult] -- ^ List of per-node results
    , edgeResults          :: [CalculatedEdgeResult] -- ^ List of per-edge results
    , isSystemConservative :: Bool                   -- ^ True if residual is negligible
    , connectedComponents  :: Int                    -- ^ Number of connected components
    , potentialDiagnostics :: SolverDiagnostics      -- ^ PCG solver convergence diagnostics
    } deriving (Show, Eq)
